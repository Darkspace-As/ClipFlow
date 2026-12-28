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
        try inbox.enqueueShareText(text)
        return .result()
    }
}

@main @MainActor struct ClipFlowApp: App {
    init() {
        FlowTheme.migrate()
        Task.detached(priority:.utility) {
            try? FileManager.default.createDirectory(at:URL.documentsDirectory.appending(path:"图字",directoryHint:.isDirectory),withIntermediateDirectories:true)
        }
    }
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
    @Published private(set) var lastShareDelivery:(received:Date,build:String)?
    @Published var clips: [Clip] = []
    @Published var previews: [UUID:Clip] = [:]
    @Published var current: UUID?
    @Published var pastePanel = false
    @Published var createFolder = false
    func captureFromButton() {
        if selected != nil { closeReader() }
        pastePanel = true
    }
    @discardableResult func saveLinks(_ text:String, folder:String? = nil) -> Bool {
        let links = Inbox.links(text).filter { link in
            guard let url = URL(string:link), url.web, let host = url.host else { return false }
            return host.contains(".") && !host.hasSuffix(".")
        }
        guard !links.isEmpty else { return false }
        do {
            let receipt = try library.inbox.start()
            receipt.input.text = links[0]
            receipt.input.link = links[0]
            receipt.input.destination = folder ?? Self.defaults.string(forKey:"futureDestination") ?? "默认收藏"
            receipt.input.autoSaveLink = true
            try receipt.commit(additionalLinks:Array(links.dropFirst()))
            if paused { notice = "已排队，任务已暂停" }
            resume()
            return true
        } catch { alert = error.localizedDescription; return false }
    }
    @Published var alert: String?
    @Published var pathID = UUID()
    @Published var area = Area.favorites
    @Published var query = ""
    @Published var selected:UUID?
    @Published var sidebar = false
    @Published var settingsPanel = false
    @Published var group:Grouping?
    @Published var definition:OrganizationEntry?
    @Published var organization = OrganizationBook()
    @Published var organizationError:String?
    @Published var selectedItems:Set<UUID> = []
    @Published var selecting = false
    @Published var organizing:[Clip] = []
    @Published var failed:[UUID:String] = [:]
    @Published var busy = false
    @Published var restoredSummary:String?
    private struct ImportSummary:Sendable {
        var added = 0, existing = 0, received = 0, repaired = 0, pendingArchives = 0
        var message:String {
            var parts = [String]()
            if pendingArchives > 0 { parts.append("待确认恢复 \(pendingArchives) 份 ZIP") }
            if repaired > 0 { parts.append("已补回 \(repaired) 个本地附件") }
            if added > 0 { parts.append("恢复 \(added) 份收藏") }
            if existing > 0 { parts.append("已有 \(existing) 份，未覆盖") }
            if received > 0 { parts.append("待预览 \(received) 项") }
            return parts.joined(separator:" · ")
        }
    }
    private var importWork:Task<ImportSummary,Error>?
    private var incomingDocuments = [URL]()
    func cancelImport() { importWork?.cancel() }
    @Published var paused = UserDefaults.standard.bool(forKey:"capture.paused") {
        didSet { UserDefaults.standard.set(paused,forKey:"capture.paused") }
    }
    @Published var recoveryNotice:String?
    @Published var savingID:UUID?
    @Published var notice:String?
    @Published var editTarget:UUID?
    @Published var pendingDrop:String?
    @Published var index = SearchIndex()
    private var readingList:[UUID] = []
    private var processor:Task<Void,Never>?
    private var resuming = false
    private var rescanRequested = false
    @Published private(set) var loadingLibrary = true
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
        let libraryView = try await library.readableEntries()
        clips = libraryView.clips
        do {
            organization = try await library.organizationBook()
            organizationError = nil
        } catch { organizationError = error.localizedDescription }
        let snapshot = try await library.captureQueue(summariesOnly:true)
        queue = snapshot.inputs
        noteShare(snapshot.inputs)
        previews = snapshot.previews
        failed = snapshot.failures.filter { $0.key != current }
        var issues = [String]()
        if !libraryView.unreadable.isEmpty { issues.append("有 \(libraryView.unreadable.count) 份收藏无法读取，已保留原件。请检查备份。") }
        if !snapshot.unreadable.isEmpty { issues.append("有 \(snapshot.unreadable.count) 条收件记录损坏，原件已保留。") }
        if snapshot.pendingDelivery { issues.append("有分享批次尚未送达，请检查可用空间并重试。") }
        recoveryNotice = issues.isEmpty ? nil : issues.joined(separator:"\n")
        if libraryView.unreadable.isEmpty {
            index.loadCacheIfNeeded(for:self)
            index.sync(clips)
        }
        if selection == nil { selected = nil }
    }
    private func noteShare(_ inputs:[Input]) {
        for input in inputs {
            if let build = input.extensionBuild, input.received > (lastShareDelivery?.received ?? .distantPast) {
                lastShareDelivery = (input.received,build)
            }
        }
    }

    // A split-screen share can arrive without any scene phase transition.
    // Merge only unseen receipts. Never reset the current editor, reader or queue.
    func receivePublished() async {
        guard !loadingLibrary, !Task.isCancelled else { return }
        do {
            let delta = try await library.captureQueue(excluding:Set(queue.map(\.id)),summariesOnly:true)
            guard !Task.isCancelled else { return }
            let known = Set(queue.map(\.id))
            if recoveryNotice == nil, delta.pendingDelivery || !delta.unreadable.isEmpty {
                recoveryNotice = "有新收件尚未送达或无法读取，原件已保留。请解锁后重试。"
            }
            let incoming = delta.inputs.filter { !known.contains($0.id) }
            guard !incoming.isEmpty else { return }
            noteShare(incoming)
            for input in incoming {
                previews[input.id] = delta.previews[input.id]
                failed[input.id] = delta.failures[input.id]
            }
            queue = (queue + incoming).sorted { $0.received > $1.received }
            if area != .inbox && incoming.contains(where:{ $0.extensionBuild != nil }) {
                notice = "已收到分享，可在任务中查看"
            }
            process()
        } catch {
            if !Task.isCancelled { recoveryNotice = "无法读取新分享，请解锁设备后重新读取。" }
        }
    }

    func reloadInbox() async {
        do { try await refresh(); process() }
        catch { if !Task.isCancelled { alert = "读取收件箱失败，请确认设备已解锁或检查本机存储。" } }
    }
    func resume() {
        guard !resuming else { rescanRequested = true; return }
        resuming = true
        perform {
            defer {
                self.resuming = false
                self.loadingLibrary = false
                if self.rescanRequested {
                    self.rescanRequested = false
                    self.resume()
                }
            }
            do { try await self.refresh() }
            catch {
                self.recoveryNotice = "资料区暂时无法读取，请确认设备已解锁并重试。"
                throw error
            }
            self.process()
        }
    }
    func process() {
        guard processor == nil, !paused, current == nil else { return }
        processor = Task {
            defer {
                processor = nil
                if Task.isCancelled && !paused { process() }
            }
            while !Task.isCancelled, !paused, current == nil, let input = queue.last(where:{
                !$0.isSharedArchive && failed[$0.id] == nil && (previews[$0.id] == nil || $0.autoSaveLink == true)
            }) {
                do {
                    if previews[input.id] == nil {
                        try await prepare(input,options:options,explicit:false)
                    } else if input.autoSaveLink == true {
                        let full = try await library.captureQueue(summariesOnly:false)
                        guard let original = full.previews[input.id] else { throw Problem("无法读取保存内容") }
                        previews[input.id] = original
                    }
                    if input.autoSaveLink == true, let ready = previews[input.id] {
                        while savingID != nil { try await Task.sleep(for:.milliseconds(150)) }
                        try Task.checkCancellation()
                        guard !paused else { break }
                        _ = try await savePreview(ready,automatic:true)
                    }
                } catch {
                    if !Task.isCancelled && input.autoSaveLink == true { notice = "保存失败，可在任务中重试" }
                    if !Task.isCancelled { failed[input.id] = error.localizedDescription }
                }
            }
        }
    }
    func pause() { paused = true; processor?.cancel() }
    func retry(_ input:Input) {
        guard current == nil else { return }
        failed[input.id] = nil
        paused = false
        process()
    }
    func prepare(_ input: Input, options: Options,explicit:Bool = true) async throws {
        guard current == nil else { throw Problem("正在处理其他任务，请稍后重试。") }
        current = input.id
        failed[input.id] = nil
        defer {
            current = nil
            if explicit { process() }
        }
        var active = options
        if context.mode == .economy && input.repair == nil { active.pictures = false }
        previews[input.id] = try await library.processCommitted(input.id,options:active,explicit:explicit,recognize:{ try LocalRecognition.text($0) })
    }
    func add(_ text:String, destination:String? = nil, onlyLink:Bool = false, bookmarks:Bool = false) throws {
        let links = bookmarks ? try LinkList.parse(text,bookmarks:true) : Inbox.links(text)
        guard links.count <= 500 else { throw Problem("一次最多收录 500 个链接。") }
        defer { resume() }
        if links.isEmpty {
            try enqueue(text,link:nil,destination:destination)
        } else {
            let receipt = try library.inbox.start()
            receipt.input.text = links.count == 1 && !bookmarks ? text : links[0]
            receipt.input.link = links[0]
            receipt.input.destination = destination
            receipt.input.sourceOnly = onlyLink
            try receipt.commit(additionalLinks:Array(links.dropFirst()))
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
    @discardableResult func savePreview(_ clip:Clip,forceVersion:Bool = false,automatic:Bool = false) async throws -> Clip {
        guard savingID == nil else { throw Problem("正在保存，请稍后再试。") }
        savingID = clip.id
        defer { savingID = nil }
        let input = queue.first { $0.id == clip.id }
        let policy = input?.duplicatePolicy.flatMap(DuplicatePolicy.init(rawValue:)) ?? .version
        let saved = try await library.save(clip,duplicates:forceVersion ? .version : policy,applyRules:true,platformTag:UserDefaults.standard.bool(forKey:"autoPlatform"))
        try await refresh()
        if !automatic { go(.favorites) }
        notice = saved.id == clip.id ? "已保存" : "已收藏 · " + policy.rawValue
        if UserDefaults.standard.bool(forKey:"openAfterSave") { open(saved) }
        return saved
    }
    func go(_ area:Area,group:Grouping? = nil,definition:OrganizationEntry? = nil) {
        if sidebar { sidebar = false }
        if area == .settings && Area.primary.contains(self.area) && self.group == nil && self.definition == nil {
            settingsPanel = true
            return
        }
        if settingsPanel { settingsPanel = false }
        if pastePanel { pastePanel = false }
        if selecting { endSelection() }
        if Area.primary.contains(area), Area.primary.contains(self.area), group == nil, definition == nil,
           self.group == nil, self.definition == nil, selected == nil {
            if self.area != area { self.area = area }
            return
        }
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
    @Published private(set) var restoringID:UUID?
    func openDocument(_ url:URL) {
        guard url.isFileURL, !incomingDocuments.contains(url) else { return }
        incomingDocuments.append(url)
        if area == .favorites, selected == nil, !selecting, group == nil, definition == nil {
            go(.inbox)
        }
        receiveNextDocument()
    }

    private func receiveNextDocument() {
        guard !busy, !incomingDocuments.isEmpty else { return }
        let url = incomingDocuments.removeFirst()
        let inbox = library.inbox
        let destination = Self.defaults.string(forKey:"futureDestination")
        busy = true
        restoredSummary = nil
        monitorImport(Task.detached(priority:.userInitiated) {
            do {
                try await inbox.enqueueDocument(url,destination:destination)
                return url.pathExtension.lowercased() == "zip" ? ImportSummary(pendingArchives:1) : ImportSummary(received:1)
            } catch is CancellationError { throw CancellationError() }
            catch let problem as Problem { throw problem }
            catch { throw Problem("无法接收文档。请在「文件」中下载原件，检查可用空间后重试。") }
        })
    }

    func restorePending(_ id:UUID, repairOnly:Bool = false) {
        guard !busy else { return }
        busy = true
        restoredSummary = nil
        restoringID = id
        monitorImport(Task { [library] in
            if repairOnly {
                let count = try await library.repairFromSharedArchive(id)
                return ImportSummary(repaired:count)
            }
            let report = try await library.restoreSharedArchive(id)
            return ImportSummary(added:report.added,existing:report.existing)
        })
    }
    func receive(_ urls:[URL], screenshots: Bool, destination:String? = nil, links:Bool = false, stageZIP:Bool = false) {
        guard !urls.isEmpty else { return }
        guard !busy else { alert = "正在导入，请稍后再试。"; return }
        busy = true
        let inbox = library.inbox
        restoredSummary = nil
        let work = Task.detached(priority:.userInitiated) { [library] () async throws -> ImportSummary in
            var summary = ImportSummary()
            let receipt = try inbox.start()
            for url in urls {
                try Task.checkCancellation()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if links {
                    guard let len = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize, len <= 5 << 20
                    else { throw Problem("请选择不超过 5 MiB 的书签或链接文件。") }
                    let list = try LinkList.parse(String(contentsOf:url,encoding:.utf8),bookmarks:["html","htm"].contains(url.pathExtension.lowercased()))
                    let batch = try inbox.start()
                    batch.input.link = list.first
                    batch.input.destination = destination
                    try batch.commit(additionalLinks:Array(list.dropFirst()))
                    summary.received += list.count
                } else if stageZIP && url.pathExtension.lowercased() == "zip" {
                    let staged = try inbox.start()
                    try staged.copy(url)
                    try Task.checkCancellation()
                    try staged.commit()
                    summary.pendingArchives += 1
                } else if url.pathExtension.lowercased() == "zip" || (try? url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true {
                    let report = try await library.restoreExport(url)
                    summary.added += report.added
                    summary.existing += report.existing
                } else if ["gpx","kml"].contains(url.pathExtension.lowercased()) {
                    let trail = try inbox.start()
                    trail.input.destination = destination
                    try trail.copy(url)
                    try trail.commit()
                    summary.received += 1
                } else { try receipt.copy(url) }
            }
            if !receipt.input.files.isEmpty {
                receipt.input.screenshots = screenshots
                receipt.input.destination = destination
                try Task.checkCancellation()
                try receipt.commit()
                summary.received += 1
            }
            return summary
        }
        monitorImport(work)
    }
    private func monitorImport(_ work:Task<ImportSummary,Error>) {
        importWork = work
        perform {
            defer {
                self.restoringID = nil
                self.importWork = nil
                self.busy = false
                self.resume()
                self.receiveNextDocument()
            }
            do {
                let summary = try await work.value
                if summary.added + summary.existing + summary.repaired > 0, self.area == .inbox {
                    self.restoredSummary = summary.message
                } else { self.notice = summary.message }
            }
            catch is CancellationError { self.notice = "已停止，已完成的导入仍保留" }
        }
    }
}
