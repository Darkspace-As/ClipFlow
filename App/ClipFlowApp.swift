import SwiftUI
import Combine
import UniformTypeIdentifiers
import Vision
import AppIntents
import ClipCore
import Intake

struct SaveToInboxIntent: AppIntent {
    static let title: LocalizedStringResource = "将链接或文字加入摘存"
    static let description: IntentDescription? = IntentDescription("保存到共享收件箱，打开摘存后预览。")
    @Parameter(title:"链接或文字") var text:String
    func perform() async throws -> some IntentResult {
        let inbox = try Inbox.shared()
        let links = Inbox.links(text)
        if links.isEmpty { try inbox.enqueue(text) }
        else { for url in links { try inbox.enqueue(links.count == 1 ? text : url,link:url) } }
        return .result()
    }
}

@main @MainActor struct ClipFlowApp: App {
    @StateObject private var store = Store()
    @StateObject private var cloud = Cloud()
    @StateObject private var playback = PlaybackController()
    var body: some Scene {
        WindowGroup {
            Home()
                .modifier(ContextModifier(state:store.context))
                .environmentObject(store)
                .environmentObject(cloud)
                .environmentObject(playback)
        }
    }
}

@MainActor final class Store: ObservableObject {
    let context = ContextState()
    let library: Library
    @Published var queue: [Input] = []
    @Published var clips: [Clip] = []
    @Published var previews: [UUID:Clip] = [:]
    @Published var current: UUID?
    @Published var alert: String?
    @Published var pathID = UUID()
    @Published var area = Area.favorites
    @Published var query = ""
    @Published var selected:UUID?
    @Published var sidebar = false
    @Published var group:Grouping?
    @Published var definition:OrganizationEntry?
    @Published var organization = OrganizationBook()
    @Published var organizationError:String?
    @Published var selectedItems:Set<UUID> = []
    @Published var selecting = false
    @Published var organizing:[Clip] = []
    @Published var failed:[UUID:String] = [:]
    @Published var busy = false
    @Published var paused = false
    @Published var notice:String?
    @Published var editTarget:UUID?
    @Published var pendingDrop:String?
    @Published var index = SearchIndex()
    private var readingList:[UUID] = []
    private var processor:Task<Void,Never>?
    var hasReadingList:Bool { !readingList.isEmpty }
    var items:[Clip] { Clip.catalog(clips,archived:true) }
    var selection:Clip? { clips.first { $0.id == selected } }
    static let defaults = (Bundle.main.object(forInfoDictionaryKey:"GroupIdentifier") as? String)
        .flatMap { UserDefaults(suiteName:$0) } ?? .standard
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
        do {
            organization = try await library.organizationBook()
            organizationError = nil
        } catch { organizationError = error.localizedDescription }
        queue = try library.inbox.list()
        var saved: [UUID:Clip] = [:]
        for input in queue { saved[input.id] = try await library.preview(input.id) }
        previews = saved
        index.sync(clips)
        if selection == nil { selected = nil }
    }
    func resume() {
        perform {
            let known = Set(self.queue.map(\.id))
            try await self.refresh()
            if self.queue.contains(where:{ !known.contains($0.id) }), self.selected == nil && self.area == .favorites {
                self.go(.inbox)
            }
            self.process()
        }
    }
    func process() {
        guard processor == nil, !paused, current == nil else { return }
        processor = Task {
            defer { processor = nil }
            while !Task.isCancelled, !paused, let input = queue.last(where:{ previews[$0.id] == nil && failed[$0.id] == nil }) {
                do { try await prepare(input,options:options,explicit:false) }
                catch { if !Task.isCancelled { failed[input.id] = error.localizedDescription } }
            }
        }
    }
    func pause() { paused = true; processor?.cancel() }
    func retry(_ input:Input) {
        failed[input.id] = nil
        paused = false
        process()
    }
    func prepare(_ input: Input, options: Options,explicit:Bool = true) async throws {
        guard current == nil else { throw Problem("正在处理其他任务，请稍后重试。") }
        current = input.id
        failed[input.id] = nil
        defer { current = nil }
        var active = options
        if context.mode == .economy && input.repair == nil { active.pictures = false }
        previews[input.id] = try await library.prepare(input,options:active,explicit:explicit,recognize:{ try LocalRecognition.text($0) })
    }
    func add(_ text:String, destination:String? = nil, onlyLink:Bool = false, bookmarks:Bool = false) throws {
        let links = bookmarks ? try LinkList.parse(text,bookmarks:true) : Inbox.links(text)
        guard links.count <= 500 else { throw Problem("一次最多收录 500 个链接。") }
        defer { resume() }
        if links.isEmpty {
            try enqueue(text,link:nil,destination:destination)
        } else {
            for link in links {
                try enqueue(links.count == 1 && !bookmarks ? text : link,link:link,destination:destination,onlyLink:onlyLink)
            }
        }
    }
    func enqueue(_ text:String,link:String?,destination:String? = nil,onlyLink:Bool = false,force:Bool = false) throws {
        let receipt = try library.inbox.start()
        receipt.input.text = text
        receipt.input.link = link
        receipt.input.forceVersion = force
        receipt.input.destination = destination
        receipt.input.sourceOnly = onlyLink
        try receipt.commit()
    }
    func recapture(_ clip:Clip) {
        guard let link = clip.original ?? clip.canonical else { alert = "未保存原网址，请从文件重新导入。"; return }
        do { try enqueue(link,link:link,force:true); showInbox() }
        catch { alert = error.localizedDescription }
    }
    @discardableResult func savePreview(_ clip:Clip,forceVersion:Bool = false) async throws -> Clip {
        let input = queue.first { $0.id == clip.id }
        let policy = input?.duplicatePolicy.flatMap(DuplicatePolicy.init(rawValue:)) ?? .version
        let saved = try await library.save(clip,duplicates:forceVersion ? .version : policy,applyRules:true,platformTag:UserDefaults.standard.bool(forKey:"autoPlatform"))
        try await refresh()
        go(.favorites)
        notice = saved.id == clip.id ? "已保存到本机" : "已收藏 · " + policy.rawValue
        if UserDefaults.standard.bool(forKey:"openAfterSave") { open(saved) }
        return saved
    }
    func go(_ area:Area,group:Grouping? = nil,definition:OrganizationEntry? = nil) {
        sidebar = false
        endSelection()
        closeReader()
        pathID = UUID()
        self.definition = definition
        self.group = group
        self.area = area
    }
    func showInbox() { go(.inbox); resume() }
    func closeReader() { selected = nil; readingList = [] }
    func open(_ clip:Clip,list:[Clip]? = nil) {
        sidebar = false
        selected = clip.id
        readingList = list?.map(\.id) ?? []
        if clip.personal.readAt == nil && !clip.isTrashed { change([clip]) { $0.readAt = Date() } }
    }
    func archiveAndNext(_ clip:Clip) {
        let next = readingList.drop { $0 != clip.id }.dropFirst().first
        perform {
            try await self.library.updatePersonal(clip.item) { $0.archived = true }
            try await self.refresh()
            guard self.selected == clip.id else { return }
            if let next, let other = self.clips.first(where:{ $0.id == next && !$0.isTrashed && !$0.isArchived }) {
                self.selected = next
                try await self.library.updatePersonal(other.item) { $0.readAt = Date() }
                try await self.refresh()
            } else { self.closeReader() }
        }
    }
    func moveToTrash(_ clip:Clip) {
        change([clip]) { $0.trashedAt = Date() }
        closeReader()
    }
    func endSelection() { selecting = false; selectedItems = [] }
    func change(_ rows:[Clip], _ edit:@escaping (inout Personal) -> Void) {
        perform {
            do {
                for id in Set(rows.map(\.item)) { try await self.library.updatePersonal(id,change:edit) }
            } catch { try? await self.refresh(); throw error }
            try await self.refresh()
        }
    }
    func receive(_ urls:[URL], screenshots: Bool, destination:String? = nil, links:Bool = false) {
        guard !urls.isEmpty else { return }
        busy = true
        perform {
            defer { self.busy = false; self.resume() }
            let inbox = self.library.inbox
            let library = self.library
            try await Task.detached {
                let receipt = try inbox.start()
                for url in urls {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    if links {
                        guard let len = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize, len <= 5 << 20
                        else { throw Problem("请选择不超过 5 MiB 的书签或链接文件。") }
                        let list = try LinkList.parse(String(contentsOf:url,encoding:.utf8),bookmarks:["html","htm"].contains(url.pathExtension.lowercased()))
                        for link in list {
                            let one = try inbox.start()
                            one.input.link = link
                            one.input.destination = destination
                            try one.commit()
                        }
                    } else if url.pathExtension.lowercased() == "zip" || (try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true {
                        _ = try await library.restore(url)
                    } else if ["gpx","kml"].contains(url.pathExtension.lowercased()) {
                        let trail = try inbox.start()
                        trail.input.destination = destination
                        try trail.copy(url)
                        try trail.commit()
                    } else { try receipt.copy(url) }
                }
                if !receipt.input.files.isEmpty {
                    receipt.input.screenshots = screenshots
                    receipt.input.destination = destination
                    try receipt.commit()
                }
            }.value
            self.notice = "已导入本机"
        }
    }
}
