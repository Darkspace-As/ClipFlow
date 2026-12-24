import SwiftUI
import UniformTypeIdentifiers
import AVKit
import WebKit
import ClipCore
import Intake

struct Preview:View {
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) private var dismiss
    let input:Input
    @State private var clip:Clip
    @State private var saving = false
    @State private var addingPage = false
    @EnvironmentObject private var cloud:Cloud
    @State private var upload = false
    init(input:Input,initial:Clip) { self.input = input; _clip = State(initialValue:initial) }
    var body:some View {
        Form {
            Section("本机保存 · 新快照") {
                TextField("标题",text:$clip.title,axis:.vertical).font(.headline)
                TextField("收藏夹",text:$clip.personal.collection)
                TextField("标签，以逗号分隔",text:$clip.personal.tags)
                Text([clip.platform,clip.author,clip.publishedText].compactMap { $0 }.joined(separator:" · "))
                    .foregroundStyle(.secondary)
                if let edited = clip.modifiedText { Text(edited).foregroundStyle(.secondary) }
                Text(clip.summary)
                Toggle("同时排队上传 115", isOn:$upload).disabled(!cloud.connected)
                if !cloud.configured { Text("115 待配置，可直接保存到本机。").font(.caption) }
                else if !cloud.connected { Text("如需上传，请先在设置中连接 115。").font(.caption) }
                ForEach(clip.warnings,id:\.self) { Text($0).foregroundStyle(.orange) }
                if let url = clip.original.flatMap({ URL(string:$0) }) { Link("打开原文",destination:url) }
            }
            Section {
                Button(input.repair == nil ? "按当前设置重新采集" : "重新执行本次补采") { retry(false) }
                if input.link != nil && input.repair == nil {
                    Button("仅保留来源与用户附件") { retry(true) }
                    if clip.bodyResult != .saved {
                        Button("为此链接补充 HTML，另建预览") { addingPage = true }
                    }
                }
            } footer: { Text("重新采集会重新生成本次预览，请先确认要保留的校订。") }
            .disabled(store.current != nil || saving)
            RepairControls(clip:clip).disabled(saving)
            Section("本次正文") {
                Article(text:clip.markdown)
                TextField("用户补充（与原文分开）",text:Binding(get:{ clip.correction ?? "" },set:{ clip.correction = $0 }),axis:.vertical)
                if let s = clip.selection { Text("选中 · "+s) }
                if let s = clip.sharedText { Text("分享附文\n" + s).foregroundStyle(.secondary) }
            }
            Media(clip:clip,root:store.library.draft(clip.id))
            if !clip.pictures.isEmpty { Section("图片文字识别 · 可修正") { TextEditor(text:$clip.ocr).frame(minHeight:100) } }
            ThreadView(clip:clip,root:store.library.draft(clip.id))
        }
        .navigationTitle("预览").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented:$addingPage,allowedContentTypes:[.html]) { result in
            guard case .success(let file) = result else {
                if case .failure(let error) = result { store.alert = error.localizedDescription }
                return
            }
            store.perform {
                let access = file.startAccessingSecurityScopedResource()
                defer { if access { file.stopAccessingSecurityScopedResource() } }
                try await store.library.supplement(clip,page:file)
                dismiss()
                store.resume()
            }
        }
        .safeAreaInset(edge:.bottom) {
            Button {
                saving = true
                store.perform {
                    defer { saving = false }
                    let committed = try await store.library.save(clip)
                    try await store.refresh()
                    dismiss()
                    store.tab = upload ? 2 : 1
                    if upload { cloud.enqueue(committed,store:store) }
                }
            } label: { Label("保存到本机",systemImage:"tray.and.arrow.down.fill").frame(maxWidth:.infinity) }
            .modifier(SaveButtonStyle()).controlSize(.large).padding().accessibilityIdentifier("capture.save")
            .disabled(saving || store.current != nil || clip.title.isEmpty)
        }
    }
    private func retry(_ linkOnly:Bool) {
        var options = store.options
        options.sourceOnly = linkOnly
        store.perform {
            try await store.prepare(input,options:options)
            if let value = store.previews[input.id] { clip = value }
        }
    }
}

struct Reader:View {
    @EnvironmentObject var store:Store
    @State private var clip:Clip
    @State private var share = false
    @Environment(\.dismiss) private var dismiss
    @State private var deleting = false
    @EnvironmentObject private var cloud:Cloud
    init(initial:Clip) { _clip = State(initialValue:initial) }
    var body:some View {
        List {
            Section {
                Text(clip.title).font(.system(.largeTitle,design:.serif,weight:.bold)).textSelection(.enabled)
                    .accessibilityIdentifier("reader.title")
                Text([clip.author,clip.publishedText,clip.platform].compactMap{$0}.joined(separator:" · ")).foregroundStyle(.secondary)
                if let s = clip.selection, !s.isEmpty { Text("选中文字\n"+s).font(.callout).textSelection(.enabled) }
                if let s = clip.sharedText { Text("分享附文\n"+s).foregroundStyle(.secondary).textSelection(.enabled) }
                Article(text:clip.markdown)
                if let correction = clip.correction { Text("用户补充").font(.headline); Text(correction).textSelection(.enabled) }
                if !clip.ocr.isEmpty { Text("图片文字识别").font(.headline); Text(clip.ocr).textSelection(.enabled) }
            }.listRowSeparator(.hidden)
            Media(clip:clip,root:store.library.saved(clip.id))
            ThreadView(clip:clip,root:store.library.saved(clip.id))
            RepairControls(clip:clip)
            Section("来源与版本") {
                if let url = clip.original.flatMap({ URL(string:$0) }), url.web {
                    Link("打开原文",destination:url)
                    Button("重新采集为新快照") {
                        do { try store.add(url.absoluteString); store.tab = 0 } catch { store.alert = error.localizedDescription }
                    }
                }
                Text(clip.provenance+" · "+clip.adapter)
                if let id = clip.sourceID { LabeledContent("内容编号",value:id).textSelection(.enabled) }
                if let handle = clip.handle { LabeledContent("作者账号",value:handle) }
                if let profile = clip.profile.flatMap({ URL(string:$0) }), profile.web { Link("作者主页",destination:profile) }
                if let publication = clip.published { LabeledContent("发布时间",value:publication.formatted()) }
                if let edited = clip.modifiedText { LabeledContent("编辑信息",value:edited) }
                if let date = clip.uploadedText { LabeledContent("来源上传时间",value:date) }
                LabeledContent("采集",value:clip.captured.formatted())
                LabeledContent("正文",value:clip.bodyResult.rawValue)
                let versions = store.clips.filter { $0.item == clip.item }
                if versions.count > 1 {
                    Picker("保存版本",selection:Binding(get:{ clip.id },set:{ id in
                        if let item = versions.first(where:{ $0.id == id }) { clip = item }
                    })) {
                        ForEach(versions) { snapshot in
                            Text(snapshot.captured.formatted(date:.numeric,time:.standard) + " · " + snapshot.bodyResult.rawValue)
                                .tag(snapshot.id)
                        }
                    }
                }
                ForEach(clip.warnings,id:\.self) { Text($0).foregroundStyle(.orange) }
            }
            Section("个人资料") {
                TextField("标签",text:$clip.personal.tags)
                TextField("收藏夹",text:$clip.personal.collection)
                TextField("高亮摘录",text:$clip.personal.highlights,axis:.vertical)
                TextField("个人笔记",text:$clip.personal.notes,axis:.vertical)
                Button("保存个人资料") { store.perform { try await store.library.annotate(clip); try await store.refresh(); store.alert = "已保存" } }
            }
            Section {
                Button("删除本机快照",role:.destructive) { deleting = true }
            }
        }
        .confirmationDialog("仅删除此快照及其附件。115 归档和独立上传任务将保留。",isPresented:$deleting,titleVisibility:.visible) {
            Button("删除本机快照",role:.destructive) {
                store.perform { try await store.library.deleteSnapshot(clip.id); try await store.refresh(); dismiss() }
            }
        }
        .navigationTitle("阅读").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu("导出",systemImage:"square.and.arrow.up") {
                Button("导出 Markdown 目录") { export(false) }
                Button("导出 ZIP 归档") { export(true) }
                Button(cloud.configured ? "上传 115 归档" : "115 待配置") { cloud.enqueue(clip,store:store) }
                    .disabled(!cloud.configured)
            }
        }
        .sheet(isPresented:$share) { if let url = store.exportURL { Activity(url:url) } }
    }
    private func export(_ zipped:Bool) {
        store.perform { store.exportURL = try await store.library.export(clip,zipped:zipped); share = true }
    }
}

struct Article:View {
    let text:String
    var body:some View {
        let blocks = text.components(separatedBy:"\n\n").filter { !$0.isEmpty }
        ForEach(blocks.indices,id:\.self) { index in
            let block = blocks[index]
            if block.hasPrefix("#") {
                Text(String(block.drop(while:{ $0 == "#" || $0 == " " }))).font(.title2.bold())
            } else if block.hasPrefix("~~~") || block.hasPrefix("|") {
                ScrollView(.horizontal) { Text(block).font(.system(.body,design:.monospaced)).textSelection(.enabled) }
            } else {
                let styled = try? AttributedString(markdown:block,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace))
                Text(styled ?? AttributedString(block)).font(.system(.body,design:.serif)).lineSpacing(7).textSelection(.enabled)
                    .environment(\.openURL,OpenURLAction { $0.web ? .systemAction : .discarded })
            }
        }
    }
}

private extension ClipCore.Role {
    var displayName: String {
        switch self {
        case .image: return "图片"
        case .cover: return "封面"
        case .thumbnail: return "缩略图"
        case .avatar: return "头像"
        case .icon: return "站点图标"
        case .video: return "视频"
        case .screenshot: return "截图"
        case .subtitle: return "字幕"
        case .document: return "文件"
        case .comment: return "评论附件"
        }
    }
}

struct Media:View {
    let clip:Clip
    let root:URL
    @State private var show = false
    @State private var selected = UUID()
    private var gallery:[Asset] { clip.pictures.filter { $0.path != nil } }
    var body:some View {
        if !clip.assets.isEmpty {
            Section("附件 · \(clip.assets.count)") {
                ForEach(clip.assets) { asset in
                    if let path = asset.path {
                        let file = root.appending(path:path)
                        if asset.role.picture {
                            Button {
                                selected = asset.id
                                show = true
                            } label: {
                                HStack {
                                    Photo(url:file,maxPixel:400).frame(width:80,height:74)
                                    VStack(alignment:.leading,spacing:3) {
                                        Text(asset.role.displayName + " · " + (asset.size.map {
                                            ByteCountFormatter.string(fromByteCount:Int64($0),countStyle:.file)
                                        } ?? "已保存"))
                                        if let caption = asset.caption, !caption.isEmpty {
                                            Text(caption).lineLimit(2).font(.caption)
                                        }
                                    }
                                }
                            }
                        } else if asset.role == .video {
                            VideoPlayer(player:AVPlayer(url:file)).frame(minHeight:210)
                        } else { ShareLink(item:file) { Label(path,systemImage:"doc") } }
                    } else {
                        VStack(alignment:.leading,spacing:3) {
                            Text("\(asset.role.displayName) · \(asset.result.rawValue)")
                            if let failure = asset.failure { Text(failure).font(.caption) }
                        }.foregroundStyle(.secondary)
                    }
                }
            }.fullScreenCover(isPresented:$show) {
                NavigationStack {
                    TabView(selection:$selected) {
                        ForEach(gallery) { asset in
                            if let path = asset.path { Photo(url:root.appending(path:path),maxPixel:3000).tag(asset.id) }
                        }
                    }.tabViewStyle(.page).toolbar { Button("关闭") { show = false } }
                }
            }
        }
    }
}

private struct Photo:View {
    let url:URL
    let maxPixel:Int
    @State private var image:UIImage?
    var body:some View {
        Group {
            if let image { Image(uiImage:image).resizable().scaledToFit().accessibilityLabel("归档图片") }
            else { Image(systemName:"photo").accessibilityLabel("图片预览不可用") }
        }.task(id:url) {
            image = await Task.detached {
                guard let src = CGImageSourceCreateWithURL(url as CFURL,nil),
                      let img = CGImageSourceCreateThumbnailAtIndex(src,0,[
                        kCGImageSourceCreateThumbnailFromImageAlways:true,
                        kCGImageSourceCreateThumbnailWithTransform:true,
                        kCGImageSourceThumbnailMaxPixelSize:maxPixel
                      ] as CFDictionary) else { return nil as UIImage? }
                return UIImage(cgImage:img)
            }.value
        }
    }
}

struct ThreadView:View {
    let clip:Clip
    let root:URL
    var body:some View {
        Section("原评论 · \(clip.comments.count) 条") {
            Text(clip.coverage.stop).font(.caption).foregroundStyle(.secondary)
            if clip.coverage.mode != .none { Text(clip.coverage.scope).font(.caption) }
            if clip.coverage.requests > 1 {
                Text("本次尝试读取 \(clip.coverage.requests) 页").font(.caption)
            }
            if let count = clip.coverage.total { Text("来源显示共 \(count) 条").font(.caption) }
            ForEach(clip.commentRows) { row in
                let c = row.comment
                VStack(alignment:.leading,spacing:5) {
                    Text([c.author,c.time].compactMap { $0 }.joined(separator:" · ")).font(.caption)
                    if let parent = c.parent {
                        Text("回复 " + (row.parentAuthor ?? "#" + parent)).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(c.content).textSelection(.enabled)
                    ForEach(c.assets,id:\.self) { id in
                        if let media = clip.assets.first(where:{ $0.id == id && $0.role == .comment }) {
                            if let path = media.path {
                                Photo(url:root.appending(path:path),maxPixel:640)
                                    .frame(maxWidth:240,maxHeight:180)
                                    .accessibilityLabel("评论配图")
                            } else {
                                Text("评论配图 · " + media.result.rawValue).font(.caption)
                            }
                        }
                    }
                    HStack {
                        if let likes = c.likes { Text("赞 \(likes)") }
                        if row.capturedReplies > 0 || (c.replies ?? 0) > 0 {
                            Text("本串已取 \(row.capturedReplies) 条回复")
                            if let count = c.replies { Text("来源显示 \(count) 条") }
                        }
                    }.font(.caption).foregroundStyle(.secondary)
                }.padding(.leading,CGFloat(min(row.depth,4)) * 14)
            }
        }
    }
}
private struct Activity:UIViewControllerRepresentable {
    let url:URL
    func makeUIViewController(context:Context) -> UIActivityViewController {
        UIActivityViewController(activityItems:[url],applicationActivities:nil)
    }
    func updateUIViewController(_ controller:UIActivityViewController,context:Context) {}
}

private struct SaveButtonStyle:ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduce
    @ViewBuilder func body(content:Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), !reduce {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent)
        }
        #else
        content.buttonStyle(.borderedProminent)
        #endif
    }
}

private struct RepairControls: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var showBrowser = false
    @State private var showReplyFiles = false
    @State private var busy = false
    let clip: Clip
    var body: some View {
        if !clip.failedPictures.isEmpty || clip.original != nil {
            Section {
                if !clip.failedPictures.isEmpty {
                    Button("重试并更新失效图片（\(clip.failedPictures.count)）") { queue(.images) }
                }
                if clip.original != nil {
                    Button("从原文补采评论与回复") { queue(.comments) }
                    if clip.canContinueComments { Button("继续上次评论分页") { queue(.moreComments) } }
                }
                if clip.sourceID != nil, ["小红书","酷安"].contains(clip.platform), store.options.mode != .none {
                    Button("从同帖 HTML 补采评论") { showReplyFiles = true }
                }
                if RenderedPage.canOpen(clip) {
                    Button("打开原网页并提取已加载内容") { showBrowser = true }
                }
            } header: { Text("补采") } footer: {
                Text("另建收件箱预览，原资料保留。网页需手动确认提取。导入评论页须能核对同帖编号或规范链接。前 N 条和授权内继续也读取所选文件附带的笔记评论。")
            }
            .disabled(busy || store.current != nil)
            .fileImporter(isPresented:$showReplyFiles,allowedContentTypes:[.html],allowsMultipleSelection:true) { result in
                guard case .success(let files) = result else {
                    if case .failure(let error) = result { store.alert = error.localizedDescription }
                    return
                }
                busy = true
                store.perform {
                    let secured = files.filter { $0.startAccessingSecurityScopedResource() }
                    defer {
                        for file in secured { file.stopAccessingSecurityScopedResource() }
                        busy = false
                    }
                    try await store.library.enqueueReplyFiles(files,for:clip,options:store.options)
                    finish()
                }
            }
            .sheet(isPresented:$showBrowser) {
                LivePageSheet(clip:clip) { showBrowser = false; finish() }
            }
        }
    }
    private func finish() {
        dismiss()
        store.tab = 0
        store.resume()
    }
    private func queue(_ kind: RepairKind) {
        if kind == .moreComments && ![CommentMode.first,.authorized].contains(store.options.mode) {
            store.alert = "请先在设置中选择前 N 条或授权内继续。"
            return
        }
        if kind == .comments && store.options.mode == .none {
            store.alert = "请先在设置中选择要采集的评论范围。"
            return
        }
        busy = true
        store.perform {
            defer { busy = false }
            try await store.library.enqueueRepair(clip,kind:kind)
            finish()
        }
    }
}

private struct PostView: UIViewRepresentable {
    let browser: PostBrowser
    func makeUIView(context: Context) -> WKWebView { browser.view }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
    static func dismantleUIView(_ uiView: WKWebView, coordinator: ()) { uiView.stopLoading() }
}

private struct LivePageSheet: View {
    let clip: Clip
    let complete: () -> Void
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var browser: PostBrowser?
    @State private var batch: VisibleReplies?
    @State private var captureTask: Task<Void,Never>?
    @State private var loadingStatus: String?
    @State private var issue: String?
    @State private var busy = false
    var body: some View {
        NavigationStack {
            VStack(spacing:8) {
                Text("临时浏览，不读取 Safari 登录态。请展开正文和需要的评论，再点提取。")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
                if let loadingStatus { ProgressView(loadingStatus).font(.footnote) }
                if let issue { Text(issue).foregroundStyle(.orange).padding(.horizontal) }
                if let browser, clip.platform == "小黑盒", !busy {
                    Button("重新加载原帖",systemImage:"arrow.clockwise") {
                        issue = nil
                        browser.reloadOriginal()
                    }.font(.footnote)
                }
                if let browser {
                    PostView(browser:browser)
                    if clip.sourceID != nil {
                        VStack(spacing:6) {
                            if ["小红书","酷安"].contains(clip.platform) && store.options.mode != .none {
                                Text("可逐页添加已展开的回复。提交后合并到新预览，关闭会丢弃未提交的选择。")
                                    .font(.caption).foregroundStyle(.secondary)
                                HStack {
                                    Button("添加本页评论") { addPage() }
                                    if let batch {
                                        Button("提交 \(batch.count) 条 · \(batch.pages) 页") { submit(batch) }
                                    }
                                }
                            }
                            if !clip.failedPictures.isEmpty {
                                Button("用本页更新失效图片") { capture(images:true) }.disabled(batch != nil)
                            }
                        }.buttonStyle(.bordered).disabled(busy).padding(.horizontal)
                    }
                }
                else if issue == nil { ProgressView() }
                else { Spacer() }
            }
            .navigationTitle(clip.platform).navigationBarTitleDisplayMode(.inline)
            .onDisappear { captureTask?.cancel(); browser?.stop() }
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("提取全文") { capture() }.disabled(busy || browser == nil || batch != nil)
                }
            }
            .task {
                do {
                    guard let file = Bundle.main.url(forResource:"Preprocess",withExtension:"js") else {
                        throw Problem("缺少网页预处理资源，请从 Safari 分享。")
                    }
                    browser = try await PostBrowser(clip:clip,scriptURL:file)
                } catch { issue = "无法打开临时网页，请从 Safari 分享。" }
            }
        }
    }
    private func addPage() {
        guard let browser else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                var pending = batch ?? VisibleReplies(clip)
                let page = try await browser.snapshot()
                try pending.append(page,for:clip,options:store.options)
                batch = pending
                issue = nil
            } catch { issue = error.localizedDescription }
        }
    }
    private func submit(_ replies:VisibleReplies) {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await store.library.enqueueRepair(clip,kind:.comments,replies:replies)
                complete()
            } catch { issue = error.localizedDescription }
        }
    }
    private func capture(images:Bool = false) {
        guard let browser else { return }
        busy = true
        issue = nil
        if !images && clip.platform == "小黑盒" { loadingStatus = "正在等候原帖正文…" }
        captureTask = Task {
            defer { busy = false; loadingStatus = nil }
            do {
                let page:RenderedPage
                if images {
                    page = try await browser.snapshot()
                } else {
                    page = try await browser.articleSnapshot { loadingStatus = $0 }
                }
                try Task.checkCancellation()
                if images {
                    try await store.library.enqueueRepair(clip,kind:.images,page:page)
                } else {
                    try await store.library.enqueuePage(page,for:clip)
                }
                complete()
            } catch { issue = error.localizedDescription }
        }
    }
}
