import Foundation

public struct Problem: LocalizedError, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public enum RepairKind: String, Codable, Sendable { case images, comments, moreComments }

/// Explicit attribution for material supplied by its owner. This is never
/// inferred from a file name, invitation or a link inside a message.
public enum ProvidedSource: String, Codable, CaseIterable, Sendable {
    case channels = "微信视频号", moments = "微信朋友圈", qzone = "QQ空间", discord = "Discord"
}

public struct Input: Codable, Identifiable {
    public var id = UUID()
    public var received = Date()
    public var text = ""
    public var link: String?
    public var html: String?
    public var suppliedPage: Bool?
    public var repair: RepairKind?
    public var visibleReplies: Data?
    public var renderedURL: String?
    public var resolvedPostID: String?
    public var selection: String?
    public var localExcerpt: Bool?
    public var providedSource: ProvidedSource?
    public var providedTitle: String?
    public var excerptSource: String?
    public var files: [String] = []
    /// Receipt-local basenames for matching co-selected Markdown images. Never filesystem paths.
    public var fileNames: [String:String]?
    public var screenshots = false
    public var destination: String?
    public var forceVersion: Bool?
    public var duplicatePolicy: String?
    /// Only the share extension tags a receipt. Never persisted in exported clips.
    public var extensionBuild: String?
    public var autoSaveLink: Bool?
    public var sourceOnly: Bool?
    /// A single shared ZIP stays pending until a person requests a restore.
    /// It is never an ordinary asset or a page to be fetched.
    public var isSharedArchive: Bool { files == ["0.zip"] }
    public init() {}
}

public extension URL {
    var web: Bool {
        ["https","http"].contains(scheme?.lowercased()) && host != nil && user == nil && password == nil
    }
}

public extension Encodable {
    func persist(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}

#if os(iOS)
/// The read is owned by one import task. Only cancel() crosses queues, as
/// supported by NSFileCoordinator. It cannot interrupt a copy already in progress.
private final class DocumentRead: @unchecked Sendable {
    private let coordinator = NSFileCoordinator(filePresenter:nil)
    func cancel() { coordinator.cancel() }

    func copy(_ url:URL, plan:Receipt.CopyPlan) throws -> Receipt.Attachment {
        let timeout = DispatchWorkItem { [weak self] in self?.cancel() }
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now() + 45,execute:timeout)
        defer { timeout.cancel() }
        var error:NSError?
        var copied:Result<Receipt.Attachment,Error>?
        try Task.checkCancellation()
        coordinator.coordinate(readingItemAt:url,options:[],error:&error) { readable in
            timeout.cancel()
            copied = Result { try plan.copy(readable,fallback:url.pathExtension,suggestedName:url.lastPathComponent) }
        }
        try Task.checkCancellation()
        if let error {
            if error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError {
                throw Problem("文件提供方未能及时交付，请先下载到本机，再重新打开。")
            }
            throw error
        }
        guard let copied else { throw Problem("文件尚不可读，请先在「文件」中下载原件。") }
        return try copied.get()
    }
}
#endif

/// Only a completed directory rename makes a receipt visible to another process.
public struct Inbox {
    public let root: URL
    public init(root: URL) { self.root = root }
    public var pending: URL { root.appendingPathComponent("Inbox") }
    public func folder(_ id: UUID) -> URL { pending.appendingPathComponent(id.uuidString) }

    #if os(iOS)
    public static func shared() throws -> Inbox {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "GroupIdentifier") as? String,
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { throw Problem("无法访问共享空间，请检查主应用、分享扩展和小组件的 App Group 与签名。") }
        return Inbox(root: root)
    }
    #endif

    /// A user can explicitly label a private text receipt. URLs embedded in
    /// that text stay in the receipt instead of creating network jobs.
    public static func privateSource(_ text:String) -> String? {
        let label = text.trimmingCharacters(in:.whitespacesAndNewlines)
        return ["微信朋友圈","微信视频号","QQ空间","Discord","Snapchat","Telegram"].first {
            label.hasPrefix("【" + $0 + "】") || label.hasPrefix("[" + $0 + "]")
        }
    }

    public static func links(_ text: String) -> [String] {
        if privateSource(text) != nil { return [] }
        var seen = Set<String>()
        return text.matches(of: #/(?i:https?)://[^\s<>"“”，。！？、；「」《》【】（）]+/#).compactMap {
            var value = String($0.output)
            // A copied embed snippet can use single quotes and HTML entities.
            // Decode the src boundary only, leaving literal URL query text alone.
            let prefix = text[..<$0.range.lowerBound].suffix(5).lowercased()
            if prefix == "src='" || prefix == "src=\"" {
                if prefix == "src='", value.last == "'" { value.removeLast() }
                value = value.replacingOccurrences(of:"&amp;",with:"&")
            }
            var balance = value.reduce(0) { $0 + ($1 == "(" ? 1 : $1 == ")" ? -1 : 0) }
            while let end = value.last {
                if ".,!;]".contains(end) { value.removeLast() }
                else if end == ")" && balance < 0 { value.removeLast(); balance += 1 }
                else { break }
            }
            guard URL(string: value)?.web == true, seen.insert(value).inserted else { return nil }
            return value
        }
    }

    public func start() throws -> Receipt { try Receipt(inbox: self) }

    /// External documents never execute a URL command or restore an archive
    /// on arrival. The provider's lease is held only until the copy commits.
    @discardableResult public func enqueueDocument(_ url:URL, destination:String? = nil) async throws -> UUID {
        let ext = url.pathExtension.lowercased()
        guard url.isFileURL, (url.host ?? "").isEmpty || url.host == "localhost",
              url.query == nil, url.fragment == nil, ["md","markdown","txt","pdf","zip"].contains(ext) else {
            throw Problem("请打开 Markdown、TXT、PDF 或摘存 ZIP。其他文件可在收录中导入。")
        }
        try Task.checkCancellation()
        let receipt = try start()
        receipt.input.destination = destination
        #if os(iOS)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let inboxURL = URL.documentsDirectory.appending(path:"Inbox",directoryHint:.isDirectory)
        guard scoped || url.resolvingSymlinksInPath().deletingLastPathComponent().path == inboxURL.resolvingSymlinksInPath().path
        else { throw Problem("未取得文件访问权限，请在「收录」中重新选择。") }
        let read = DocumentRead()
        let plan = try receipt.nextCopy()
        let copied = try await withTaskCancellationHandler {
            try read.copy(url,plan:plan)
        } onCancel: { read.cancel() }
        try receipt.accept(copied)
        #else
        try receipt.copy(url)
        #endif
        try Task.checkCancellation()
        return try receipt.commit()
    }

    @discardableResult public func enqueue(_ text: String, link: String? = nil) throws -> UUID {
        let receipt = try start()
        receipt.input.text = text
        receipt.input.link = link ?? Self.links(text).first
        return try receipt.commit()
    }

    /// Both shortcut entry points publish all links or none, like the share extension.
    @discardableResult public func enqueueShareText(_ text:String) throws -> UUID {
        let links = Self.links(text)
        guard let link = links.first else { return try enqueue(text) }
        let receipt = try start()
        receipt.input.text = links.count == 1 ? text : link
        receipt.input.link = link
        return try receipt.commit(additionalLinks:Array(links.dropFirst()))
    }

    @discardableResult public func enqueueProvided(_ source: ProvidedSource, title: String = "", text: String,
                                                  attachments: [URL] = [], screenshots: Bool = false,
                                                  destination: String? = nil) throws -> UUID {
        let name = title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard name.count <= 300, name.rangeOfCharacter(from:.newlines) == nil else {
            throw Problem("请填写 300 字以内的单行标题。")
        }
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || !attachments.isEmpty else {
            throw Problem("请提供自己的文字、文本文件、图片、视频或 PDF。")
        }
        let receipt = try start()
        receipt.input.providedSource = source
        receipt.input.providedTitle = name.isEmpty ? nil : name
        receipt.input.text = text
        receipt.input.destination = destination
        receipt.input.screenshots = screenshots
        for file in attachments {
            guard ["txt","md","pdf","png","jpg","jpeg","heic","heif","webp","gif","avif","bmp","tiff","tif","mp4","mov","m4v"]
                .contains(file.pathExtension.lowercased()) else { throw Problem("可附带 TXT、MD、PDF、图片或本地视频。") }
            try receipt.copy(file)
        }
        return try receipt.commit()
    }

    /// An explicit excerpt is one local receipt, even when the quoted words
    /// contain several other URLs. Never treat those links as new jobs.
    @discardableResult public func enqueueExcerpt(source:String, title:String = "", text:String,
                                                   destination:String? = nil, attachments:[URL] = [],
                                                   via:String? = nil, screenshots:Bool = false) throws -> UUID {
        let address = source.trimmingCharacters(in:.whitespacesAndNewlines)
        let name = title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard address.utf8.count <= 8192, address.rangeOfCharacter(from:.whitespacesAndNewlines) == nil,
              let url = URL(string:address), url.web, url.host?.isEmpty == false else {
            throw Problem("请单独填写这段文字对应的 http 或 https 原文网址。")
        }
        guard name.count <= 300, name.rangeOfCharacter(from:.newlines) == nil else {
            throw Problem("请填写 300 字以内的单行标题。")
        }
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { throw Problem("请先粘贴选中文字。") }
        let receipt = try start()
        if let page = via?.trimmingCharacters(in:.whitespacesAndNewlines), !page.isEmpty {
            guard page.utf8.count <= 8192, page.rangeOfCharacter(from:.whitespacesAndNewlines) == nil,
                  let source = URL(string:page), source.web, source.host?.isEmpty == false else {
                throw Problem("摘录出处应为单独的网页地址，不要包含登录信息。")
            }
            if page != address { receipt.input.excerptSource = page }
        }
        receipt.input.localExcerpt = true
        receipt.input.screenshots = screenshots
        receipt.input.link = address
        receipt.input.text = name
        receipt.input.selection = text
        receipt.input.destination = destination
        for file in attachments {
            guard ["pdf","png","jpg","jpeg","heic","heif","webp","gif","avif","bmp","tiff","tif"].contains(file.pathExtension.lowercased()) else {
                throw Problem("选文仅可附带 PDF 或图片。")
            }
            try receipt.copy(file)
        }
        return try receipt.commit()
    }

    /// Only a completed batch is visible. Moving a child consumes that entry,
    /// so reopening after interruption cannot enqueue an already delivered URL.
    private func deliverBatches() throws -> Bool {
        let fm = FileManager.default
        var incomplete = false
        try fm.createDirectory(at:pending,withIntermediateDirectories:true)
        for batch in try fm.contentsOfDirectory(at:pending,includingPropertiesForKeys:nil) {
            let name = batch.lastPathComponent
            guard name.hasPrefix(".ready-"), UUID(uuidString:String(name.dropFirst(7))) != nil else { continue }
            do {
                let members = try fm.contentsOfDirectory(at:batch,includingPropertiesForKeys:nil)
                for member in members {
                    guard let id = UUID(uuidString:member.lastPathComponent) else { throw Problem("收件批次异常，已保留文件。") }
                    do { try fm.moveItem(at:member,to:folder(id)) }
                    catch { if fm.fileExists(atPath:member.path) { throw error } }
                }
                if try fm.contentsOfDirectory(atPath:batch.path).isEmpty { try fm.removeItem(at:batch) }
            } catch {
                // A damaged or locked batch should not hold up unrelated shares.
                if fm.fileExists(atPath:batch.path) { incomplete = true }
            }
        }
        return incomplete
    }

    /// Only the committed receipt is authoritative for parsing and duplicate checks.
    public func load(_ id:UUID) throws -> Input {
        let url = folder(id).appendingPathComponent("input.json")
        let input = try JSONDecoder().decode(Input.self,from:Data(contentsOf:url,options:.mappedIfSafe))
        guard input.id == id, input.files.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("/") && !$0.contains("\\") })
        else { throw Problem("收件记录不一致。") }
        return input
    }

    /// A foreground observer can look for newly published directories without
    /// decoding every queued Safari page a second time.
    public func scan(excluding known:Set<UUID> = [], summariesOnly:Bool = false) throws -> (inputs:[Input], unreadable:[UUID], pendingDelivery:Bool) {
        let fm = FileManager.default
        let pendingDelivery = (try? deliverBatches()) ?? true
        var inputs = [Input](), unreadable = [UUID]()
        for dir in try fm.contentsOfDirectory(at:pending,includingPropertiesForKeys:nil,options:.skipsHiddenFiles) {
            guard let id = UUID(uuidString:dir.lastPathComponent), !known.contains(id) else { continue }
            do {
                var input = try load(id)
                if summariesOnly {
                    // Do not retain every multi-MiB Safari payload on the main actor.
                    input.html = nil
                    input.selection = nil
                    input.visibleReplies = nil
                    input.text = String(input.text.prefix(240))
                }
                inputs.append(input)
            } catch { unreadable.append(id) }
        }
        return (inputs.sorted { $0.received > $1.received },unreadable,pendingDelivery)
    }

    public func list() throws -> [Input] {
        let scan = try scan()
        guard scan.unreadable.isEmpty, !scan.pendingDelivery else { throw Problem("收件记录不一致，已保留原始文件。") }
        return scan.inputs
    }
}

public final class Receipt {
    public var input = Input()
    private let inbox: Inbox
    private let staging: URL
    private var total = 0
    private var fileNames = [String:String]()
    private var committed = false
    public static let allowed = Set("png jpg jpeg heic heif gif webp avif tif tiff bmp mp4 mov m4v pdf txt md html htm vtt srt gpx kml".split(separator: " ").map(String.init))
    /// Generic image providers often return an extensionless lease. Read a
    /// bounded header, never the whole image or any URL embedded in the file.
    public static func rasterSuffix(_ data:Data) -> String? {
        if data.starts(with:[0xff,0xd8,0xff]) { return "jpg" }
        if data.starts(with:[137,80,78,71,13,10,26,10]) { return "png" }
        if data.starts(with:"GIF8".utf8) { return "gif" }
        if data.starts(with:"RIFF".utf8), data.dropFirst(8).starts(with:"WEBP".utf8) { return "webp" }
        if data.dropFirst(4).starts(with:"ftypavif".utf8) { return "avif" }
        if data.dropFirst(4).starts(with:"ftyphei".utf8) { return "heic" }
        return nil
    }
    init(inbox: Inbox) throws {
        self.inbox = inbox
        staging = inbox.pending.appendingPathComponent("." + input.id.uuidString)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
    }
    deinit { if !committed { try? FileManager.default.removeItem(at: staging) } }

    /// Pass only this immutable snapshot to NSItemProvider's completion queue.
    public struct CopyPlan: Sendable {
        fileprivate let folder: URL
        fileprivate let index: Int
        fileprivate let remaining: Int
        private func basename(_ value:String) -> String? {
            guard !value.isEmpty, value.utf8.count <= 255, value != ".", value != "..",
                  !value.contains("/"), !value.contains("\\"), !value.contains(":"),
                  value.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
            return value.precomposedStringWithCanonicalMapping
        }
        public func copy(_ source: URL, fallback: String? = nil, suggestedName:String? = nil) throws -> Attachment {
            let suffix = source.pathExtension.lowercased()
            let temporary = ["","tmp","temp"].contains(suffix)
            var ext = temporary ? (fallback ?? "").lowercased() : suffix
            let suggested = suggestedName.flatMap(basename)
            if ext == "markdown" || (["txt",""].contains(ext) &&
                (["md","markdown"].contains(fallback ?? "") ||
                 ["md","markdown"].contains(((suggested ?? "") as NSString).pathExtension.lowercased()))) {
                ext = "md"
            }
            let fm = FileManager.default
            func size(_ url: URL) throws -> Int {
                let facts = try fm.attributesOfItem(atPath:url.path)
                guard facts[.type] as? FileAttributeType == .typeRegular,
                      let n = (facts[.size] as? NSNumber)?.intValue, n > 0, n <= 512 << 20, n <= remaining
                else { throw Problem("文件无效或超出限制，请分批导入。") }
                return n
            }
            guard source.isFileURL else { throw Problem("请从文件 App 重新分享。") }
            let expected = try size(source)
            if temporary, ["","jpg","jpeg","png","gif","webp","avif","heic"].contains(ext) {
                let handle = try FileHandle(forReadingFrom:source)
                defer { try? handle.close() }
                if let header = try handle.read(upToCount:32), let actual = Receipt.rasterSuffix(header) {
                    ext = actual
                }
            }
            guard Receipt.allowed.contains(ext) || ext == "zip" else { throw Problem("不支持此附件类型。") }
            if ext == "zip", index > 0 { throw Problem("请每次单独分享一份摘存 ZIP。") }
            let destination = folder.appendingPathComponent("\(index)." + ext)
            try fm.copyItem(at:source,to:destination)
            do {
                guard try size(destination) == expected else { throw Problem("复制时文件发生变化，请重试。") }
                var name = suggested ?? basename(source.lastPathComponent)
                if let stem = suggested, (stem as NSString).pathExtension.isEmpty {
                    name = basename(stem + "." + ext)
                }
                return Attachment(plan:self,url:destination,size:expected,originalName:name)
            } catch {
                try? fm.removeItem(at:destination)
                throw error
            }
        }
    }

    public struct Attachment: Sendable {
        fileprivate let plan: CopyPlan
        fileprivate let url: URL
        fileprivate let size: Int
        fileprivate let originalName: String?
    }

    public func nextCopy() throws -> CopyPlan {
        guard !input.isSharedArchive else { throw Problem("请每次单独分享一份摘存 ZIP。") }
        guard !committed, input.files.count < 80 else { throw Problem("接收已结束或附件过多，请分批分享。") }
        return CopyPlan(folder:staging,index:input.files.count,remaining:(768 << 20) - total)
    }

    public func accept(_ file: Attachment) throws {
        guard !committed, file.plan.folder == staging, file.plan.index == input.files.count,
              file.size <= (768 << 20) - total else { throw Problem("附件顺序已变化，请重新分享。") }
        input.files.append(file.url.lastPathComponent)
        fileNames[file.url.lastPathComponent] = file.originalName
        total += file.size
    }

    public func copy(_ source: URL, fallback: String? = nil) throws {
        try accept(nextCopy().copy(source,fallback:fallback))
    }

    public func appendShareText(_ text:String) throws {
        guard !committed else { throw Problem("接收已结束。") }
        // Some hosts repeat attributedContentText as a separate plain-text item.
        guard !text.isEmpty, input.text != text else { return }
        let separator = input.text.isEmpty || input.text.hasSuffix("\n") ? "" : "\n"
        guard text.utf8.count <= (2 << 20) - input.text.utf8.count - separator.utf8.count
        else { throw Problem("分享文字过长，请分批分享或改用文件。") }
        input.text += separator + text
    }

    @discardableResult public func commitShare(explicitLinks:[String] = []) throws -> UUID {
        // File captions and quoted Safari selections are not requests to
        // fetch URLs. Keep explicit links supplied by separate providers.
        let hasDocument = input.files.contains { ["md","txt","zip","pdf","html","htm"].contains(($0 as NSString).pathExtension) }
        let inferred = !hasDocument && input.html == nil && input.selection == nil ? Inbox.links(input.text) : []
        input.link = input.link ?? inferred.first
        return try commit(additionalLinks:inferred + explicitLinks)
    }

    @discardableResult public func commit(additionalLinks:[String] = [], freeze: ((URL) throws -> Void)? = nil) throws -> UUID {
        guard !committed, !input.files.isEmpty || !input.text.isEmpty || input.link != nil || input.html != nil,
              (input.selection?.utf8.count ?? 0) <= 2 << 20, input.text.utf8.count <= 2 << 20, (input.html?.utf8.count ?? 0) <= 5 << 20,
              input.link.map({ URL(string: $0)?.web == true }) ?? true
        else { throw Problem("未收到可用内容或网页过大，请分享链接或选中文字。") }
        if input.isSharedArchive {
            guard input.link == nil, input.html == nil, input.repair == nil, input.providedSource == nil,
                  input.localExcerpt != true, additionalLinks.isEmpty, freeze == nil
            else { throw Problem("请将 ZIP 和其他分享内容分开发送。") }
        }
        let files = try FileManager.default.contentsOfDirectory(atPath:staging.path).filter { $0 != "input.json" }
        guard files.count == input.files.count, Set(files) == Set(input.files) else {
            throw Problem("仍有附件未登记，请重新分享。")
        }
        guard (input.repair != nil) == (freeze != nil) else { throw Problem("补采任务缺少原有资料。") }
        #if os(iOS)
        if let group = Bundle.main.object(forInfoDictionaryKey:"GroupIdentifier") as? String,
           let prefs = UserDefaults(suiteName:group) {
            input.duplicatePolicy = input.duplicatePolicy ?? prefs.string(forKey:"futureDuplicates")
            input.destination = input.destination ?? prefs.string(forKey:"futureDestination")
        }
        #endif
        try freeze?(staging.appendingPathComponent("baseline"))
        if input.providedSource == nil, input.isSharedArchive || input.files.contains(where:{ $0.hasSuffix(".md") }) {
            input.fileNames = fileNames
        }
        try input.persist(to: staging.appendingPathComponent("input.json"))
        var seen = Set([input.link].compactMap { $0 })
        let others = additionalLinks.filter { seen.insert($0).inserted }
        guard seen.count <= 500, others.allSatisfy({ $0.utf8.count <= 8192 && URL(string:$0)?.web == true }) else {
            throw Problem("请检查链接，一次最多收录 500 个网址。")
        }
        let fm = FileManager.default
        if others.isEmpty {
            try fm.moveItem(at:staging,to:inbox.folder(input.id))
        } else {
            guard freeze == nil, input.providedSource == nil, input.localExcerpt != true else { throw Problem("请单独分享这份内容。") }
            let batch = inbox.pending.appendingPathComponent(".batch-" + input.id.uuidString)
            try fm.createDirectory(at:batch,withIntermediateDirectories:false)
            defer { try? fm.removeItem(at:batch) }
            for (offset,link) in others.enumerated() {
                var child = Input()
                child.received = input.received.addingTimeInterval(-Double(offset + 1) / 1000)
                child.link = link
                child.text = link
                child.destination = input.destination
                child.sourceOnly = input.sourceOnly
                child.autoSaveLink = input.autoSaveLink
                child.duplicatePolicy = input.duplicatePolicy
                child.extensionBuild = input.extensionBuild
                let target = batch.appendingPathComponent(child.id.uuidString)
                try fm.createDirectory(at:target,withIntermediateDirectories:false)
                try child.persist(to:target.appendingPathComponent("input.json"))
            }
            try fm.moveItem(at:staging,to:batch.appendingPathComponent(input.id.uuidString))
            try fm.moveItem(at:batch,to:inbox.pending.appendingPathComponent(".ready-" + input.id.uuidString))
        }
        committed = true
        return input.id
    }
}
