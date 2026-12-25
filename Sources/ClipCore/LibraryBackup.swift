import Foundation
import Intake
import ZIPFoundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

public struct LocalBackup: Identifiable, Sendable {
    public let id: UUID
    public let created: Date
    public let bytes: Int
    public let url: URL
}

public struct BackupReport: Sendable {
    public let added: Int
    public let existing: Int
    public let keptPersonal: Int
    public let disabledRules: Int
}

// A backup preserves the exact archive bytes AND today's editable sidecars.
// A batch export instead renders separate, readable documents and contains no backup index.
private struct BackupIndex: Codable {
    let kind: String
    let version: Int
    let created: Date
    let files: [Record]

    static let name = "ClipFlowBackup.json"
    static let rules = "Rules.json"
    static let invalid = Problem("备份损坏、版本不支持或超出容量限制。请选取原始的整库备份 ZIP。")
    static let conflict = Problem("本机与备份含相同编号但内容不同的记录。请在空资料库恢复，本次未覆盖记录。")
    static let maxBytes = 16 << 30
    static let maxFiles = 50_000
    static let maxIndex = 24 << 20

    static func snapshot(_ id: UUID) -> String { "Library/" + id.uuidString }
    static func personal(_ id: UUID) -> String { "Personal/" + id.uuidString + ".json" }

    static func uuid(_ string: String) -> UUID? {
        guard let id = UUID(uuidString:string), id.uuidString == string else { return nil }
        return id
    }

    static func sizeLimit(_ path: String) -> Int? {
        if path == Library.organizationFile { return 4 << 20 }
        if path == name || path == rules { return maxIndex }
        let parts = path.components(separatedBy:"/")
        if parts.count == 2, parts[0] == "Personal",
           let id = uuid(String(parts[1].dropLast(5))), path == personal(id) { return maxIndex }
        guard (3...4).contains(parts.count), parts[0] == "Library", uuid(parts[1]) != nil else { return nil }
        let file = parts.dropFirst(2).joined(separator:"/")
        guard BundleIO.valid(file) else { return nil }
        return BundleIO.limit(file)
    }

    // The same streaming path checks a freshly written copy before publication
    // and verifies incoming files during extraction, without a second ZIP in RAM.
    static func read(_ input: URL, to stage: URL? = nil) throws -> [String: Record] {
        guard input.isFileURL, try input.bytes <= maxBytes + (64 << 20) else { throw invalid }
        let archive = try Archive(url:input, accessMode:.read)
        var checked: [String:(size:Int, sha256:String)] = [:]
        var manifest = Data()
        var total = 0
        for entry in archive {
            try Task.checkCancellation()
            let path = entry.path
            guard entry.type == .file, checked.count <= maxFiles, checked[path] == nil,
                  let limit = sizeLimit(path), entry.uncompressedSize <= UInt64(limit) else { throw invalid }
            var handle: FileHandle?
            if let stage, path != name {
                let file = stage.at(path)
                try file.deletingLastPathComponent().mkdir()
                guard !fm.fileExists(atPath:file.path), fm.createFile(atPath:file.path,contents:nil) else { throw invalid }
                handle = try FileHandle(forWritingTo:file)
            }
            defer { try? handle?.close() }
            var count = 0
            var hash = SHA256()
            let crc = try archive.extract(entry) { data in
                try Task.checkCancellation()
                count += data.count
                total += data.count
                guard count <= entry.uncompressedSize, total <= maxBytes + maxIndex else { throw invalid }
                if path == name { manifest.append(data) }
                hash.update(data:data)
                try handle?.write(contentsOf:data)
            }
            guard count == entry.uncompressedSize, crc == entry.checksum else { throw invalid }
            try handle?.close()
            handle = nil
            checked[path] = (count, hash.finalize().map { String(format:"%02x",$0) }.joined())
        }
        guard checked.removeValue(forKey:name) != nil, total - manifest.count <= maxBytes else { throw invalid }
        let index = try JSONDecoder().decode(Self.self, from:manifest)
        guard index.kind == "ClipFlow.Library", index.version == 1, index.files.count == checked.count,
              checked.keys.contains(where:{ $0.hasPrefix("Library/") }) else { throw invalid }
        for record in index.files {
            try Task.checkCancellation()
            guard let file = checked.removeValue(forKey:record.path),
                  file.size == record.size, file.sha256 == record.sha256 else { throw invalid }
        }
        return Dictionary(uniqueKeysWithValues:index.files.map { ($0.path, $0) })
    }
}

// All pending moves are within the App Group volume. The journal lists only
// additions. Its atomic deletion commits the batch. On interruption, entries()
// runs recovery before exposing the library. No existing file is replaced.
struct BackupTransaction {
    let root: URL
    var stage: URL { root.at(".ClipFlowRestore") }
    var journal: URL { stage.at(".moves.json") }

    func publish(_ additions: [Record]) throws {
        try additions.persist(to:journal)
        do {
            for record in additions {
                try Task.checkCancellation()
                let target = root.at(record.path)
                try target.deletingLastPathComponent().mkdir()
                guard !fm.fileExists(atPath:target.path) else { throw BackupIndex.conflict }
                try fm.moveItem(at:stage.at(record.path),to:target)
            }
            try fm.removeItem(at:journal)
        } catch {
            try recover()
            throw error
        }
    }

    func recover() throws {
        guard fm.fileExists(atPath:stage.path) else { return }
        let flags = try stage.resourceValues(forKeys:[.isDirectoryKey, .isSymbolicLinkKey])
        guard flags.isDirectory == true, flags.isSymbolicLink != true else { throw BackupIndex.invalid }
        if fm.fileExists(atPath:journal.path) {
            let moves = try journal.read([Record].self)
            for move in moves.reversed() {
                let source = stage.at(move.path), installed = root.at(move.path)
                let parts = move.path.components(separatedBy:"/")
                let folder = parts.count == 2 && parts.first == "Library" && BackupIndex.uuid(parts[1]) != nil
                guard folder || move.path == BackupIndex.rules || move.path == Library.organizationFile ||
                        (move.path.hasPrefix("Personal/") && BackupIndex.sizeLimit(move.path) != nil)
                else { throw BackupIndex.invalid }
                guard !fm.fileExists(atPath:source.path), fm.fileExists(atPath:installed.path) else { continue }
                // Never roll back a user change made after an unexpected shutdown.
                if folder {
                    guard (try? BundleIO.check(installed)) != nil,
                          try Record("manifest.json",in:installed).sha256 == move.sha256 else { continue }
                } else {
                    guard try Record(move.path,in:root) == move else { continue }
                }
                try source.deletingLastPathComponent().mkdir()
                try fm.moveItem(at:installed,to:source)
            }
            try fm.removeItem(at:journal)
        }
        try fm.removeItem(at:stage)
    }
}

extension Library {
    public func recoverPendingBackup() throws {
        try BackupTransaction(root:inbox.root).recover()
    }

    private var automaticFolder: URL { inbox.root.at(".ClipFlowAutomaticBackups") }

    public func automaticBackups() throws -> [LocalBackup] {
        let folder = automaticFolder
        guard fm.fileExists(atPath:folder.path) else { return [] }
        let flags = try folder.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard flags.isDirectory == true, flags.isSymbolicLink != true else { throw BackupIndex.invalid }
        let children = try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
        return try children.compactMap { url -> LocalBackup? in
            let parts = url.deletingPathExtension().lastPathComponent.components(separatedBy:"_")
            guard url.pathExtension == "zip", parts.count == 3, parts[0] == "ClipFlow",
                  let id = BackupIndex.uuid(parts[2]), let seconds = Int(parts[1]),
                  (0...253402300799).contains(seconds), String(seconds) == parts[1] else { return nil }
            return LocalBackup(id:id,created:Date(timeIntervalSince1970:Double(seconds)),bytes:try url.bytes,url:url)
        }.sorted { $0.created > $1.created }
    }

    // Called only on an opted-in foreground transition. A temporary archive in
    // the same container is checked before rename and before pruning old copies.
    @discardableResult public func automaticBackupIfDue(at date:Date = Date(), calendar:Calendar = .current) throws -> Bool {
        let copies = try automaticBackups()
        guard let seconds = Int(exactly:date.timeIntervalSince1970.rounded(.down)),
              (0...253402300799).contains(seconds) else { throw BackupIndex.invalid }
        if let last = copies.first, last.created >= calendar.startOfDay(for:date) { return false }
        var folder = automaticFolder
        try folder.mkdir()
        #if canImport(Darwin)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        #endif
        let pending = folder.at(".pending")
        if fm.fileExists(atPath:pending.path) { try fm.removeItem(at:pending) }
        let archive = try makeBackup(at:date,in:pending)
        defer { try? fm.removeItem(at:pending) }
        try Task.checkCancellation()
        let destination = folder.at("ClipFlow_\(seconds)_\(UUID().uuidString).zip")
        try fm.moveItem(at:archive,to:destination)
        for old in copies.dropFirst(2) { try fm.removeItem(at:old.url) }
        return true
    }

    public func verifyBackup(_ url:URL) throws {
        _ = try BackupIndex.read(url)
    }

    public func removeAutomaticBackup(_ id: UUID) throws {
        guard let copy = try automaticBackups().first(where:{ $0.id == id }) else {
            throw Problem("备份已被移除，请刷新。")
        }
        try fm.removeItem(at:copy.url)
    }

    public func makeBackup() throws -> URL {
        try makeBackup(at:Date(),in:fm.temporaryDirectory.at(UUID().uuidString))
    }

    private func makeBackup(at date:Date,in temporary:URL) throws -> URL {
        let clips = try entries()
        guard !clips.isEmpty else { throw Problem("请先保存至少一条收藏，再创建整库备份。") }
        let root = inbox.root
        let result = temporary.at("ClipFlow-Backup-\(UUID().uuidString).zip")
        try temporary.mkdir()
        var complete = false
        defer { if !complete { try? fm.removeItem(at:temporary) } }
        let zip = try Archive(url:result,accessMode:.create)
        var records: [Record] = []
        var total = 0
        func append(_ path: String) throws {
            try Task.checkCancellation()
            guard let cap = BackupIndex.sizeLimit(path), try root.at(path).bytes <= cap,
                  records.count < BackupIndex.maxFiles else { throw BackupIndex.invalid }
            let record = try Record(path,in:root)
            total += record.size
            guard total <= BackupIndex.maxBytes else { throw BackupIndex.invalid }
            try zip.addEntry(with:path,relativeTo:root)
            records.append(record)
        }

        var items = Set<UUID>()
        for clip in clips {
            try Task.checkCancellation()
            let folder = saved(clip.id)
            let raw = try BundleIO.check(folder)
            guard raw.id == clip.id, raw.item == clip.item else { throw BackupIndex.invalid }
            items.insert(raw.item)
            for name in try BundleIO.inventory(folder).sorted() {
                try append(BackupIndex.snapshot(clip.id) + "/" + name)
            }
        }
        for item in items.sorted(by:{ $0.uuidString < $1.uuidString }) {
            let path = BackupIndex.personal(item)
            if fm.fileExists(atPath:root.at(path).path) { try append(path) }
        }
        let categories = root.at(Self.organizationFile)
        if fm.fileExists(atPath:categories.path) {
            try categories.read(OrganizationBook.self).validate()
            try append(Self.organizationFile)
        }
        let rules = root.at(BackupIndex.rules)
        if fm.fileExists(atPath:rules.path) {
            try rules.read(RuleBook.self).validate()
            try append(BackupIndex.rules)
        }
        let manifest = temporary.at(BackupIndex.name)
        try BackupIndex(kind:"ClipFlow.Library",version:1,created:date,files:records).persist(to:manifest)
        guard try manifest.bytes <= BackupIndex.maxIndex else { throw BackupIndex.invalid }
        try zip.addEntry(with:BackupIndex.name,relativeTo:temporary)
        try fm.removeItem(at:manifest)
        _ = try BackupIndex.read(result)
        try Task.checkCancellation()
        complete = true
        return result
    }

    public func restoreBackup(_ source: URL, includeRules: Bool = false) throws -> BackupReport {
        let root = inbox.root
        let existing = try entries()
        let transaction = BackupTransaction(root:root)
        let stage = transaction.stage
        try stage.mkdir()
        defer {
            // Leave the journal intact if an I/O error also interrupted rollback.
            if !fm.fileExists(atPath:transaction.journal.path) { try? fm.removeItem(at:stage) }
        }
        let records = try BackupIndex.read(source,to:stage)
        let snapshotIDs = Set(records.keys.compactMap { path -> UUID? in
            let parts = path.components(separatedBy:"/")
            return parts.first == "Library" ? BackupIndex.uuid(parts[1]) : nil
        })
        guard !snapshotIDs.isEmpty else { throw BackupIndex.invalid }

        let existingItems = Set(existing.map(\.item))
        var identities: [UUID:String] = [:]
        for clip in existing { identities[clip.item] = clip.identity }
        var additions: [Record] = []
        var owners = Set<UUID>()
        for id in snapshotIDs.sorted(by:{ $0.uuidString < $1.uuidString }) {
            try Task.checkCancellation()
            let path = BackupIndex.snapshot(id), folder = stage.at(path)
            try folder.at("assets").mkdir()
            let clip = try BundleIO.check(folder)
            guard clip.id == id else { throw BackupIndex.invalid }
            if let prior = identities[clip.item], prior != clip.identity { throw BackupIndex.conflict }
            identities[clip.item] = clip.identity
            owners.insert(clip.item)
            var entry = try Record("manifest.json",in:folder)
            if fm.fileExists(atPath:saved(id).path) {
                _ = try BundleIO.check(saved(id))
                guard try Record("manifest.json",in:saved(id)) == entry else { throw BackupIndex.conflict }
                continue
            }
            entry.path = path
            additions.append(entry)
        }
        let added = additions.count
        var preserved = 0
        for record in records.values where record.path.hasPrefix("Personal/") {
            let file = stage.at(record.path)
            guard let owner = BackupIndex.uuid(file.deletingPathExtension().lastPathComponent),
                  owners.contains(owner) else { throw BackupIndex.invalid }
            _ = try file.read(Personal.self)
            if existingItems.contains(owner) || fm.fileExists(atPath:root.at(record.path).path) {
                preserved += 1
            } else {
                additions.append(record)
            }
        }
        if let record = records[Self.organizationFile] {
            try stage.at(Self.organizationFile).read(OrganizationBook.self).validate()
            if !fm.fileExists(atPath:root.at(Self.organizationFile).path) { additions.append(record) }
        }
        var disabled = 0
        if records[BackupIndex.rules] != nil {
            let file = stage.at(BackupIndex.rules)
            var book = try file.read(RuleBook.self)
            try book.validate()
            if includeRules && !fm.fileExists(atPath:root.at(BackupIndex.rules).path) {
                for index in book.rules.indices { book.rules[index].enabled = false }
                disabled = book.rules.count
                try RuleBook(rules:book.rules).persist(to:file)
                additions.append(try Record(BackupIndex.rules,in:stage))
            }
        }
        try Task.checkCancellation()
        try transaction.publish(additions)
        return BackupReport(added:added,existing:snapshotIDs.count-added,keptPersonal:preserved,disabledRules:disabled)
    }

    /// Retain the staged ZIP on failure, cancellation or process death. If the
    /// app exits after publication, retrying checks snapshot identity again.
    public func restoreSharedArchive(_ id:UUID) throws -> BackupReport {
        let folder = inbox.folder(id)
        let input = try folder.at("input.json").read(Input.self)
        guard input.id == id, input.isSharedArchive else { throw BundleIO.invalid }
        try Task.checkCancellation()
        let report = try restoreExport(folder.at("0.zip"))
        do { try discard(id) }
        catch { throw Problem("归档已恢复，暂存 ZIP 未能移除。可重新校验或丢弃这条收件。") }
        return report
    }

    /// Accept the original single export, the numbered batch layout and
    /// Archives/<source>/<year>/<month>/<UUID>. A backup has its own importer.
    public func restoreExport(_ source:URL) throws -> BackupReport {
        guard source.isFileURL else { throw BundleIO.invalid }
        if source.pathExtension.lowercased() == "zip" {
            guard try source.bytes <= BackupIndex.maxBytes + (64 << 20) else { throw BundleIO.invalid }
            let archive = try Archive(url:source,accessMode:.read)
            if archive[BackupIndex.name] != nil { throw Problem("请在设置的备份与恢复中选择整库备份。") }
            if archive["manifest.json"] == nil { return try restoreBatch(archive) }
        }
        let known = Set(try entries().map(\.id))
        let clip = try restore(source)
        let exists = known.contains(clip.id)
        return BackupReport(added:exists ? 0 : 1,existing:exists ? 1 : 0,keptPersonal:exists ? 1 : 0,disabledRules:0)
    }

    private func restoreBatch(_ archive:Archive) throws -> BackupReport {
        let existing = try entries()
        let transaction = BackupTransaction(root:inbox.root)
        let stage = transaction.stage
        try stage.mkdir()
        defer { if !fm.fileExists(atPath:transaction.journal.path) { try? fm.removeItem(at:stage) } }
        let organized = archive["index.md"] != nil
        var folders = [UUID:String](), names = Set<String>()
        var total = 0, index = Data()
        for entry in archive {
            try Task.checkCancellation()
            let path = entry.path
            guard path.utf8.count < 260, entry.type == .file, names.count < BackupIndex.maxFiles,
                  names.insert(path.lowercased()).inserted else { throw BundleIO.invalid }
            var handle:FileHandle?
            if path == "index.md" {
                guard entry.uncompressedSize <= BackupIndex.maxIndex else { throw BundleIO.invalid }
            } else {
                let parts = path.components(separatedBy:"/")
                let depth = organized ? 5 : 1
                guard (depth+1...depth+2).contains(parts.count) else { throw BundleIO.invalid }
                let prefix = parts.prefix(depth).joined(separator:"/")
                let id:UUID
                if organized {
                    guard parts[0] == "Archives", parts[1].wholeMatch(of:#/[A-Za-z0-9_-]{1,64}/#) != nil,
                          parts[2].wholeMatch(of:#/[0-9]{4}/#) != nil,
                          parts[3].wholeMatch(of:#/(?:0[1-9]|1[0-2])/#) != nil,
                          let uuid = BackupIndex.uuid(parts[4]) else { throw BundleIO.invalid }
                    id = uuid
                } else {
                    guard let match = prefix.wholeMatch(of:#/[1-9][0-9]{0,5}-(.+)/#),
                          let uuid = BackupIndex.uuid(String(match.1)) else { throw BundleIO.invalid }
                    id = uuid
                }
                let member = parts.dropFirst(depth).joined(separator:"/")
                guard folders[id] == nil || folders[id] == prefix, BundleIO.valid(member),
                      entry.uncompressedSize <= BundleIO.limit(member) else { throw BundleIO.invalid }
                folders[id] = prefix
                // Never use an archive path directly as a filesystem path.
                let target = stage.at(BackupIndex.snapshot(id)).at(member)
                try target.deletingLastPathComponent().mkdir()
                guard !fm.fileExists(atPath:target.path), fm.createFile(atPath:target.path,contents:nil) else { throw BundleIO.invalid }
                handle = try FileHandle(forWritingTo:target)
            }
            defer { try? handle?.close() }
            var count = 0
            let crc = try archive.extract(entry) { data in
                try Task.checkCancellation()
                total += data.count
                count += data.count
                guard count <= entry.uncompressedSize, total <= BackupIndex.maxBytes else { throw BundleIO.invalid }
                if let handle { try handle.write(contentsOf:data) } else { index.append(data) }
            }
            try handle?.close()
            handle = nil
            guard count == entry.uncompressedSize, crc == entry.checksum else { throw BundleIO.invalid }
        }
        guard !folders.isEmpty else { throw BundleIO.invalid }
        if organized {
            let text = String(decoding:index,as:UTF8.self)
            let links = text.matches(of:#/\]\((Archives/[^)\n]+)/article\.md\)/#).map { String($0.1) }
            guard links.count == folders.count, Set(links) == Set(folders.values) else { throw BundleIO.invalid }
        }
        var additions = [Record]()
        var identities = [UUID:String]()
        for clip in existing { identities[clip.item] = clip.identity }
        let owners = Set(identities.keys)
        var preserved = Set<UUID>()
        for id in folders.keys.sorted(by:{ $0.uuidString < $1.uuidString }) {
            try Task.checkCancellation()
            let path = BackupIndex.snapshot(id), folder = stage.at(path)
            try folder.at("assets").mkdir()
            let clip = try BundleIO.check(folder)
            guard clip.id == id, identities[clip.item] == nil || identities[clip.item] == clip.identity
            else { throw BackupIndex.conflict }
            identities[clip.item] = clip.identity
            if owners.contains(clip.item) { preserved.insert(clip.item) }
            if fm.fileExists(atPath:saved(id).path) {
                try checkDuplicate(clip,from:folder)
            } else {
                var move = try Record("manifest.json",in:folder)
                move.path = path
                additions.append(move)
            }
        }
        try Task.checkCancellation()
        try transaction.publish(additions)
        return BackupReport(added:additions.count,existing:folders.count-additions.count,
                            keptPersonal:preserved.count,disabledRules:0)
    }

    /// One independently restorable v2 directory per snapshot. Never use
    /// user-supplied titles or imported host names as path components.
    private func markdownFolder(_ clip:Clip) -> String {
        let source = PlatformRegistry.all.first { $0.id == clip.platformID || ($0.name == clip.platform && clip.platformID == nil) }
        let slug = source?.id ?? (clip.original == nil ? "local" : "web")
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT:0)!
        let parts = calendar.dateComponents([.year,.month],from:clip.captured)
        let date = String(format:"%04d/%02d",parts.year ?? 0,parts.month ?? 0)
        return "Archives/\(slug)/\(date)/\(clip.id.uuidString)"
    }

    public func batchExport(_ clips: [Clip], organized:Bool = false) throws -> URL {
        guard !clips.isEmpty else { throw Problem("请先选择要导出的收藏。") }
        let current = Dictionary(grouping:try entries(),by:\.id)
        var index = ["# 摘存 · ClipFlow", ""]
        var count = organized ? 1 : 0, bytes = 0
        let tooLarge = Problem("本批归档超过可恢复的大小或文件数，请分批导出。")
        let temporary = fm.temporaryDirectory.at(UUID().uuidString)
        try temporary.mkdir()
        let output = temporary.at("ClipFlow-Markdown-\(UUID().uuidString).zip")
        var complete = false
        defer { if !complete { try? fm.removeItem(at:temporary) } }
        let archive = try Archive(url:output,accessMode:.create)
        var seen = Set<UUID>()
        for requested in clips where seen.insert(requested.id).inserted {
            try Task.checkCancellation()
            guard let clip = current[requested.id]?.first(where:{ $0.item == requested.item }),
                  !organized || (!clip.isTrashed && clip.personal.hidden == requested.personal.hidden) else {
                throw Problem("有收藏已变更，请刷新列表后重选。")
            }
            let folder = try export(clip,zipped:false)
            defer { try? fm.removeItem(at:folder.deletingLastPathComponent()) }
            let prefix = organized ? markdownFolder(clip) : "\(seen.count)-\(clip.id.uuidString)"
            if organized {
                let title = clip.displayTitle.components(separatedBy:.newlines).joined(separator:" ")
                    .replacingOccurrences(of:"\\",with:"\\\\")
                    .replacingOccurrences(of:"[",with:"\\[").replacingOccurrences(of:"]",with:"\\]")
                    .replacingOccurrences(of:"<",with:"&lt;")
                index.append("- [\(title)](\(prefix)/article.md) · \(clip.localContentLabel)")
            }
            for path in try BundleIO.inventory(folder).sorted() {
                try Task.checkCancellation()
                count += 1
                bytes += try folder.at(path).bytes
                guard count <= BackupIndex.maxFiles, bytes <= BackupIndex.maxBytes else { throw tooLarge }
                try archive.addEntry(with:"\(prefix)/\(path)",fileURL:folder.at(path))
            }
        }
        if organized {
            let file = temporary.at("index.md")
            let contents = Data(index.joined(separator:"\n").utf8)
            guard contents.count <= BackupIndex.maxIndex, bytes + contents.count <= BackupIndex.maxBytes else { throw tooLarge }
            try contents.write(to:file)
            defer { try? fm.removeItem(at:file) }
            try archive.addEntry(with:"index.md",fileURL:file)
        }
        try Task.checkCancellation()
        complete = true
        return output
    }
}
