import SwiftUI
import UniformTypeIdentifiers
import Vision
import AppIntents
import ClipCore
import Intake

struct SaveToInboxIntent: AppIntent {
    static var title: LocalizedStringResource = "将链接或文字加入摘存"
    static var description = IntentDescription("保存到共享收件箱，打开摘存后预览。")
    @Parameter(title:"链接或文字") var text:String
    func perform() async throws -> some IntentResult {
        let inbox = try Inbox.shared()
        let links = Inbox.links(text)
        if links.isEmpty { try inbox.enqueue(text) }
        else { for url in links { try inbox.enqueue(text,link:url) } }
        return .result()
    }
}

@main struct ClipFlowApp: App {
    @StateObject private var store = Store()
    @StateObject private var cloud = Cloud()
    var body: some Scene {
        WindowGroup { Home().environmentObject(store).environmentObject(cloud) }
    }
}

@MainActor final class Store: ObservableObject {
    let library: Library
    @Published var queue: [Input] = []
    @Published var clips: [Clip] = []
    @Published var previews: [UUID:Clip] = [:]
    @Published var current: UUID?
    @Published var alert: String?
    @Published var tab = 0
    @Published var exportURL: URL?
    @Published var options = Options() {
        didSet {
            if let data = try? JSONEncoder().encode(options) { UserDefaults.standard.set(data,forKey:"capture.options") }
        }
    }
    let localOnly: Bool
    init() {
        if let shared = try? Inbox.shared() {
            library = Library(inbox:shared)
            localOnly = false
        } else {
            library = Library(inbox:Inbox(root:URL.applicationSupportDirectory.appending(path:"ClipFlow")))
            localOnly = true
        }
        if let data = UserDefaults.standard.data(forKey:"capture.options"),
           let options = try? JSONDecoder().decode(Options.self,from:data) { self.options = options }
    }
    func perform(_ work: @escaping @MainActor () async throws -> Void) {
        Task { do { try await work() } catch { alert = error.localizedDescription } }
    }
    func refresh() async throws {
        clips = try await library.entries()
        queue = try library.inbox.list()
        var saved: [UUID:Clip] = [:]
        for input in queue { saved[input.id] = try await library.preview(input.id) }
        previews = saved
    }
    func resume() {
        perform {
            try await self.refresh()
            guard self.current == nil else { return }
            while let input = self.queue.last(where:{ self.previews[$0.id] == nil }) {
                try await self.prepare(input,options:self.options)
            }
        }
    }
    func prepare(_ input: Input, options: Options) async throws {
        guard current == nil else { throw Problem("正在处理其他任务，请稍后重试。") }
        current = input.id
        defer { current = nil }
        previews[input.id] = try await library.prepare(input,options:options,recognize:{ url in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans","zh-Hant","en-US"]
            request.usesLanguageCorrection = true
            try VNImageRequestHandler(url:url,options:[:]).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator:"\n")
        })
    }
    func add(_ text:String) throws {
        let links = Inbox.links(text)
        if links.isEmpty { try library.inbox.enqueue(text) }
        else { for link in links { try library.inbox.enqueue(text,link:link) } }
        resume()
    }
    func receive(_ urls:[URL], screenshots: Bool) {
        perform {
            let inbox = self.library.inbox
            let library = self.library
            try await Task.detached {
                let receipt = try inbox.start()
                for url in urls {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    if url.pathExtension.lowercased() == "zip" || (try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true {
                        _ = try await library.restore(url)
                    } else { try receipt.copy(url) }
                }
                if !receipt.input.files.isEmpty {
                    receipt.input.screenshots = screenshots
                    try receipt.commit()
                }
            }.value
            self.resume()
        }
    }
}

private enum SectionName:Int,CaseIterable,Identifiable {
    case inbox, library, tasks, settings
    var id:Int { rawValue }
    var name:String { ["收件箱","资料库","任务","设置"][rawValue] }
    var icon:String { ["tray","books.vertical","checklist","gearshape"][rawValue] }
}
struct Home: View {
    @EnvironmentObject private var store:Store
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var size
    var body: some View {
        Group {
            if size == .regular {
                NavigationSplitView {
                    List(SectionName.allCases) { section in
                        Button { store.tab = section.id } label: { Label(section.name,systemImage:section.icon) }
                            .listRowBackground(store.tab == section.id ? Color.accentColor.opacity(0.12) : Color.clear)
                    }.navigationTitle("摘存")
                } detail: { page(SectionName(rawValue:store.tab) ?? .inbox).id(store.tab) }
            } else {
                TabView(selection:$store.tab) {
                    ForEach(SectionName.allCases) { section in
                        page(section).tabItem { Label(section.name,systemImage:section.icon) }.tag(section.id)
                    }
                }
            }
        }
        .tint(Color("Accent"))
        .task { store.resume() }
        .onChange(of:phase) { _,value in if value == .active { store.resume() } }
        .alert("摘存",isPresented:Binding(get:{ store.alert != nil },set:{ if !$0 { store.alert = nil } })) {
            Button("好",role:.cancel) {}
        } message: { Text(store.alert ?? "") }
    }
    private func page(_ section:SectionName) -> some View {
        NavigationStack {
            Group {
                switch section {
                case .inbox: CaptureList()
                case .library: Shelf()
                case .tasks: Jobs()
                case .settings: Preferences()
                }
            }.navigationTitle(section.name)
        }
    }
}

struct CaptureList:View {
    @EnvironmentObject var store:Store
    @State private var text = ""
    @FocusState private var typing:Bool
    @State private var importing = false
    @State private var screenshots = false
    var body: some View {
        List {
            if store.localOnly { Text("仅主应用可用。请为两个目标配置相同的 App Group 后使用分享。").foregroundStyle(.orange) }
            Section {
                TextField("粘贴链接、分享文本或笔记",text:$text,axis:.vertical).lineLimit(2...6)
                    .focused($typing).accessibilityIdentifier("capture.input")
                HStack {
                    PasteButton(payloadType:String.self) { values in text = values.joined(separator:"\n") }
                    Spacer()
                    Button("加入收件箱",systemImage:"plus.circle.fill") {
                        do { try store.add(text); text = ""; typing = false } catch { store.alert = error.localizedDescription }
                    }.buttonStyle(.borderedProminent).disabled(text.isEmpty).accessibilityIdentifier("capture.add")
                }
                Menu {
                    Button("文件、图片或本地视频") { screenshots = false; importing = true }
                    Button("截图与文字识别") { screenshots = true; importing = true }
                    Button("恢复 ZIP 或归档目录") { screenshots = false; importing = true }
                } label: { Label("从文件导入",systemImage:"folder.badge.plus") }
            } footer: { Text("打开摘存后依次处理。链接会请求公开网页，可在设置中关闭图片下载。") }
            Section("待确认 · \(store.queue.count)") {
                if store.queue.isEmpty {
                    ContentUnavailableView("还没有摘存", systemImage:"square.and.arrow.down",
                        description:Text("在 Safari 或照片中点分享，选择「摘存」。"))
                }
                ForEach(store.queue) { input in
                    if let clip = store.previews[input.id] {
                        NavigationLink { Preview(input:input,initial:clip) } label: { ClipRow(clip:clip) }
                            .accessibilityIdentifier("capture.preview")
                            .swipeActions { Button("丢弃", role:.destructive) {
                                store.perform { try await store.library.discard(input.id); try await store.refresh() }
                            } }
                    } else {
                        HStack {
                            if store.current == input.id { ProgressView() }
                            Text(input.link ?? input.text).lineLimit(2)
                            Spacer()
                            Button("重试") { store.resume() }.disabled(store.current != nil)
                        }
                    }
                }
            }
        }.fileImporter(isPresented:$importing,allowedContentTypes:[.data,.folder],allowsMultipleSelection:true) { result in
            do { store.receive(try result.get(),screenshots:screenshots) } catch { store.alert = error.localizedDescription }
        }
    }
}
struct ClipRow:View {
    let clip:Clip
    var body:some View {
        VStack(alignment:.leading,spacing:7) {
            Text(clip.platform + "  ·  " + (clip.author ?? clip.category)).font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
            Text(clip.title).font(.headline).lineLimit(2)
            Text(clip.summary).font(.caption).foregroundStyle(.secondary)
            if let warning = clip.warnings.first { Text(warning).font(.caption).foregroundStyle(.orange) }
        }.padding(.vertical,6)
    }
}
struct Shelf:View {
    @EnvironmentObject var store:Store
    @State private var query = ""
    @State private var source = ""
    @State private var tag = ""
    @State private var folder = ""
    @State private var category = ""
    private var matches:[Clip] {
        store.clips.filter { c in
            (source.isEmpty || source == c.platform) && (folder.isEmpty || folder == c.personal.collection) &&
            (category.isEmpty || category == c.category) &&
            (tag.isEmpty || c.personal.tags.components(separatedBy:CharacterSet(charactersIn:",， ")).contains(tag)) &&
            c.matches(query)
        }
    }
    var body:some View {
        let groups = Dictionary(grouping:matches,by:\.item)
        let preferred = groups.values.compactMap { Clip.preferred($0) }.sorted { $0.captured > $1.captured }
        List {
            ForEach(preferred) { clip in
                NavigationLink { Reader(initial:clip) } label: {
                    VStack(alignment:.leading) {
                        ClipRow(clip:clip)
                        if let versions = groups[clip.item], versions.count > 1 {
                            Text("\(versions.count) 个匹配版本 · 优先显示可读版本")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }.accessibilityIdentifier("shelf.open")
            }
        }
        .overlay { if matches.isEmpty { ContentUnavailableView("没有匹配的资料",systemImage:"books.vertical") } }
        .searchable(text:$query,prompt:"搜索正文、评论、OCR 与笔记")
        .toolbar {
            Menu("筛选",systemImage:"line.3.horizontal.decrease.circle") {
                choices("来源",$source,store.clips.map(\.platform))
                choices("类型",$category,store.clips.map(\.category))
                choices("收藏夹",$folder,store.clips.map(\.personal.collection))
                choices("标签",$tag,store.clips.flatMap { $0.personal.tags.components(separatedBy:CharacterSet(charactersIn:",， ")) })
                Button("清除筛选") { source = ""; category = ""; tag = ""; folder = "" }
            }
        }
    }
    private func choices(_ title:String,_ selection:Binding<String>,_ values:[String]) -> some View {
        Picker(title,selection:selection) {
            Text("全部").tag("")
            ForEach(Set(values).subtracting([""]).sorted(),id:\.self) { Text($0).tag($0) }
        }
    }
}
struct Jobs:View {
    @EnvironmentObject var store:Store
    var body:some View {
        List {
            CloudTasks()
            Section("接收") {
                ForEach(store.queue) { input in
                    VStack(alignment:.leading) {
                        Text(store.previews[input.id]?.title ?? input.link ?? "文件与文字").lineLimit(2)
                        Text(store.current == input.id ? "正在提取" : store.previews[input.id] == nil ? "待处理" : "请在收件箱确认").foregroundStyle(.secondary)
                    }
                }
                Button("继续处理") { store.resume() }.disabled(store.current != nil)
            }
            Section("本机快照 · \(store.clips.count)") {
                ForEach(store.clips) { clip in
                    NavigationLink { Reader(initial:clip) } label: { ClipRow(clip:clip) }
                }
            }
        }
    }
}
struct Preferences:View {
    @EnvironmentObject private var cloud:Cloud
    @EnvironmentObject var store:Store
    var body:some View {
        Form {
            Section("采集设置") {
                Toggle("保存页面图片",isOn:$store.options.pictures)
                Picker("评论",selection:$store.options.mode) {
                    ForEach(CommentMode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }
                Stepper("最多 \(store.options.limit) 条",value:$store.options.limit,in:1...500)
                if store.options.mode != .none {
                    Stepper("每次最多 \(store.options.commentPageBudget) 页",value:$store.options.commentPageBudget,in:1...8)
                    Text("小红书和酷安可手动逐页添加已展开的回复。前 N 条和授权内继续还会跟随原帖明确给出的公开评论分页链接，含首页。").font(.footnote)
                }
            }
            Section("115 网盘") {
                NavigationLink(cloud.configured ? "连接与归档目录" : "115 待配置") { CloudSettings() }
            }
            Section("隐私") {
                Text("本机进行文字识别，不读取浏览器 Cookie。只保存用户导入的视频文件。")
            }
        }
    }
}
