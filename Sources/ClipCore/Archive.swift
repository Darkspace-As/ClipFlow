import Foundation
import Intake
import ZIPFoundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

let fm = FileManager.default
extension URL {
    func at(_ path: String) -> URL { appendingPathComponent(path) }
    func mkdir() throws { try fm.createDirectory(at: self, withIntermediateDirectories: true) }
    var bytes: Int { get throws {
        // On Darwin URL resource values can survive replacement of a file at the same URL.
        let facts = try fm.attributesOfItem(atPath:path)
        guard facts[.type] as? FileAttributeType == .typeRegular, let size = facts[.size] as? NSNumber
        else { throw Problem("只允许普通文件。") }
        return size.intValue
    } }
    func digest<H: HashFunction>(_ type: H.Type, range: Range<Int>? = nil, cancellable:Bool = false) throws -> String {
        let file = try FileHandle(forReadingFrom: self)
        defer { try? file.close() }
        var remaining = try range?.count ?? bytes
        if let range { try file.seek(toOffset: UInt64(range.lowerBound)) }
        var hash = H()
        while remaining > 0 {
            if cancellable { try Task.checkCancellation() }
            guard let data = try file.read(upToCount: min(remaining, 1 << 20)), !data.isEmpty
            else { throw Problem("文件读取不完整。") }
            hash.update(data: data)
            remaining -= data.count
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
    func read<T: Decodable>(_ type: T.Type) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: self))
    }
}

struct Record: Codable, Equatable {
    var path: String
    var size: Int
    var sha256: String
    init(_ path: String, in folder: URL, cancellable:Bool = false) throws {
        self.path = path
        size = try folder.at(path).bytes
        sha256 = try folder.at(path).digest(SHA256.self,cancellable:cancellable)
    }
}

struct Manifest: Codable {
    var version = 2
    var snapshot: UUID
    var source: String?
    var scope: Coverage
    var missing: [String]
    var results: [String: Outcome]
    var files: [Record]
}

public enum BundleIO {
    static let legacy: Set<String> = ["metadata.json","comments.json","article.md","comments.md","manifest.json"]
    static let fixed = legacy.union(["personal.md"])
    static let invalid = Problem("归档不完整、已损坏或格式不受支持，请重新导出。")
    static func valid(_ path: String) -> Bool {
        if fixed.contains(path) { return true }
        guard path.wholeMatch(of: #/assets/[0-9]{1,4}\.[a-z0-9]{1,6}/#) != nil else { return false }
        return path.hasSuffix(".svg") || Receipt.allowed.contains((path as NSString).pathExtension)
    }
    static func limit(_ name:String) -> Int {
        if name.hasSuffix(".svg") { return PassiveSVG.limit }
        return fixed.contains(name) ? 24 << 20 : 512 << 20
    }

    static func validate(_ clip: Clip) throws {
        let ids = Set(clip.assets.map(\.id))
        let comments = Set(clip.comments.map(\.id))
        guard clip.assets.count <= 256, ids.count == clip.assets.count, comments.count == clip.comments.count,
              clip.coverage.fetched == comments.count, clip.comments.count <= 10000,
              [clip.original,clip.canonical,clip.profile].compactMap({ $0 }).allSatisfy({ URL(string: $0)?.web == true })
        else { throw invalid }
        var paths = Set<String>()
        for (index,a) in clip.assets.enumerated() {
            guard index == a.order, (a.result == .saved) == (a.path != nil),
                  a.source.map({ URL(string: $0)?.web == true }) ?? true else { throw invalid }
            if let path = a.path {
                guard path.hasPrefix("assets/"), valid(path), paths.insert(path).inserted,
                      let size = a.size, size > 0, size <= limit(path) else { throw invalid }
            } else if a.size != nil { throw invalid }
        }
        let parents = Dictionary(uniqueKeysWithValues: clip.comments.map { ($0.id,$0.parent) })
        for c in clip.comments {
            guard !c.id.isEmpty, c.pendingPictures == nil, ids.isSuperset(of:c.assets) else { throw invalid }
            var seen: Set<String> = [c.id], parent = c.parent
            while let key = parent {
                guard seen.insert(key).inserted, seen.count <= 128 else { throw invalid }
                parent = parents[key] ?? nil // A parent may lie outside the captured range.
            }
        }
        guard ReadingDocument.validReferences(clip.markdown,paths:paths),
              clip.displayBody == clip.markdown || ReadingDocument.validReferences(clip.displayBody,paths:paths)
        else { throw invalid }
    }

    static func imageLabel(_ value:String) -> String {
        value.components(separatedBy:.newlines).joined(separator:" ")
            .replacingOccurrences(of:"\\",with:"&#92;")
            .replacingOccurrences(of:"[",with:"&#91;").replacingOccurrences(of:"]",with:"&#93;")
            .replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
    }

    static func article(_ c: Clip) throws -> String {
        // JSON-quoted scalars are valid YAML and cannot terminate the header
        // with an embedded newline in an untrusted page title or author name.
        func scalar<T:Encodable>(_ value:T) throws -> String {
            let data = try JSONEncoder().encode(value)
            return String(decoding:data,as:UTF8.self).replacingOccurrences(of:"\u{2028}",with:"\\u2028")
                .replacingOccurrences(of:"\u{2029}",with:"\\u2029").replacingOccurrences(of:"\u{85}",with:"\\u0085")
        }
        let iso = ISO8601DateFormatter()
        var head = try ["---","title: " + scalar(c.displayTitle),"clipflow: " + scalar(c.item),
                        "snapshot: " + scalar(c.id),"platform: " + scalar(c.platform),
                        "tags: " + scalar(c.tagNames),"folder: " + scalar(c.personal.collection),
                        "collected: " + scalar(iso.string(from:c.firstSaved))]
        if let id = c.platformID { head.append("platform_id: " + (try scalar(id))) }
        if let kind = c.sourceKind { head.append("content_type: " + (try scalar(kind))) }
        if let method = c.contentSourceLabel { head.append("content_source: " + (try scalar(method))) }
        head.append("offline: " + (try scalar(c.localContentLabel)))
        if let author = c.displayAuthor { head.append("author: " + (try scalar(author))) }
        if let source = c.original { head.append("source: " + (try scalar(source))) }
        if let published = c.published { head.append("published: " + (try scalar(iso.string(from:published)))) }
        head.append("---")
        let literal = c.excerptOnly == true || c.adapter.hasSuffix("/user") || c.platformID == "kuaishou"
        let heading = literal ? Clip.sharedLiteral(c.displayTitle) : c.displayTitle
        var lines = [head.joined(separator:"\n"), "# " + heading]
        if let author = c.displayAuthor { lines.append("作者 · " + author) }
        if let date = c.publishedText { lines.append("发布 · " + date) }
        if let date = c.modifiedText { lines.append("编辑信息 · \(date)") }
        if let date = c.uploadedText { lines.append("来源上传时间 · " + date) }
        if let facts = c.sourceDetails { lines.append("页面资料 · " + Clip.sharedLiteral(facts)) }
        if let pending = c.unloadedImages, pending > 0 {
            lines.append("正文另有 \(pending) 处图片未加载，未收录这些图片。")
        }
        if let url = c.original { lines.append("[查看原文](\(url))") }
        if c.excerptOnly == true {
            lines.append("## 选文（非全文）")
            if let via = c.excerptSource, let address = URL(string:via), address.web {
                lines.append("摘录出处 · <\(address.absoluteString)>")
            }
        }
        // An external Markdown viewer must not silently contact a site for
        // pictures that were skipped or unavailable. Keep their links usable
        // and keep the original, retryable syntax in metadata.json.
        var paths = [String:String](), remote = Set<String>()
        for picture in c.pictures where picture.role != .comment {
            guard let source = picture.source else { continue }
            if let path = picture.path {
                if paths[source] == nil || picture.role == .image { paths[source] = path }
            } else { remote.insert(source) }
        }
        let body = ReadingDocument.localizeImages(c.displayBody,paths:paths,linkOnly:remote)
        let original = c.displayBody == c.markdown ? body :
            ReadingDocument.localizeImages(c.markdown,paths:paths,linkOnly:remote)
        lines.append(body)
        if c.displayBody != c.markdown { lines.append((c.excerptOnly == true ? "## 来源选文\n\n" : "## 来源原文\n\n") + original) }
        if let correction = c.correction, !correction.isEmpty { lines.append("## 用户补充\n\n" + correction) }
        if let selection = c.separateSelection, !selection.isEmpty { lines.append("## 选中文字\n\n" + selection) }
        if let text = c.sharedText, !text.isEmpty { lines.append("## 分享附文\n\n" + text) }
        if !c.ocr.isEmpty { lines.append("## 图片文字识别（可校订）\n\n" + c.ocr) }
        let replyAssets = Set(c.comments.flatMap(\.assets))
        for a in c.assets {
            if a.role == .comment && replyAssets.contains(a.id) { continue }
            guard let path = a.path else {
                lines.append("- \(a.role.rawValue) · \(a.result.rawValue) \(a.source ?? "")")
                continue
            }
            if !original.contains("](\(path))") && !body.contains("](\(path))") {
                let prefix = a.role.picture ? "!" : ""
                lines.append("\(prefix)[\(imageLabel(a.caption ?? a.role.rawValue))](\(path))")
            }
        }
        lines += ["[个人笔记与摘录](personal.md) · [原评论](comments.md)"]
        return lines.joined(separator:"\n\n")
    }

    public static func write(_ c: Clip, files: URL, to folder: URL) throws {
        try validate(c)
        try folder.at("assets").mkdir()
        var paths = fixed.subtracting(["manifest.json"])
        for asset in c.assets {
            if let path = asset.path {
                try fm.copyItem(at: files.at(path), to: folder.at(path))
                paths.insert(path)
            }
        }
        var meta = c
        meta.comments = []
        try meta.persist(to: folder.at("metadata.json"))
        try c.comments.persist(to: folder.at("comments.json"))
        try Data(article(c).utf8).write(to: folder.at("article.md"))
        var annotations = ["# 个人笔记",c.personal.notes,"## 摘录",c.personal.highlights]
        if let text = c.personal.cardDescription { annotations.append("## 自写简介\n\n" + text) }
        if let path = c.chosenCover?.path { annotations.append("## 自选封面\n\n![封面](\(path))") }
        annotations.append("[返回正文](article.md)")
        try Data(annotations.joined(separator:"\n\n").utf8).write(to:folder.at("personal.md"))
        var text = ["# 原评论 · 实取 \(c.comments.count) 条"]
        if let total = c.coverage.total { text.append("来源显示 \(total) 条") }
        text.append(c.coverage.scope + " · " + c.coverage.sort + " · " + c.coverage.stop)
        // Group the readable copy by thread. JSON retains acquisition order.
        let attachmentIndex = Dictionary(uniqueKeysWithValues:c.assets.map { ($0.id,$0) })
        for row in c.commentRows {
            let item = row.comment
            let title = String(repeating:"#",count:min(6,2+row.depth))
            let author = (item.author ?? "未知作者").replacingOccurrences(of:"<",with:"&lt;")
            var lines = ["\(title) \(author) · \(item.id) · \(item.kind.rawValue)"]
            if let id = item.parent { lines.append("回复 \(id)") }
            var details: [String] = []
            if let time = item.time { details.append(time) }
            if let count = item.likes { details.append("赞 \(count)") }
            if row.capturedReplies > 0 || (item.replies ?? 0) > 0 {
                details.append("本串已取 \(row.capturedReplies) 条回复")
                if let count = item.replies { details.append("来源显示 \(count) 条回复") }
            }
            if !details.isEmpty { lines.append(details.joined(separator:" · ")) }
            lines.append(item.content.replacingOccurrences(of:"<",with:"&lt;"))
            for id in item.assets {
                guard let asset = attachmentIndex[id] else { continue }
                if let path = asset.path {
                    lines.append((asset.role.picture ? "!" : "") + "[评论附件](\(path))")
                } else {
                    lines.append("评论附件 · \(asset.result.rawValue)")
                }
            }
            text.append(lines.joined(separator:"\n\n"))
        }
        try Data(text.joined(separator:"\n\n").utf8).write(to: folder.at("comments.md"))
        let records = try paths.sorted().map { try Record($0, in: folder) }
        var missing = c.warnings + c.assets.filter { $0.result != .saved }.map { "\($0.order) · \($0.result.rawValue)" }
        if c.coverage.mode != .none { missing.append(c.coverage.stop) }
        try Manifest(snapshot:c.id, source:c.original, scope:c.coverage, missing:missing, results:c.results,
                     files:records).persist(to: folder.at("manifest.json"))
        _ = try check(folder)
    }

    /// Enumerate just the two allowed levels. Never follow imported symlinks.
    static func inventory(_ folder: URL) throws -> [String] {
        var files: [String] = [], total = 0, sawAssets = false
        for dir in ["","assets/"] {
            let base = dir.isEmpty ? folder : folder.at("assets")
            // ZIP tools omit empty directories. Referenced assets are still
            // mandatory and checked against both metadata and manifest below.
            if !dir.isEmpty && !sawAssets { continue }
            let flags = try base.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            guard flags.isDirectory == true, flags.isSymbolicLink != true else { throw invalid }
            for url in try fm.contentsOfDirectory(at:base,includingPropertiesForKeys:nil) {
                let name = dir + url.lastPathComponent
                if name == "assets" { sawAssets = true; continue }
                let size = try url.bytes
                guard valid(name), size <= limit(name), files.count < 262 else { throw invalid }
                total += size
                guard total <= 850 << 20 else { throw invalid }
                files.append(name)
            }
        }
        return files
    }

    public static func check(_ folder:URL) throws -> Clip {
        try validated(folder,cancellable:false)
    }

    static func validated(_ folder:URL, cancellable:Bool) throws -> Clip {
        let paths = try inventory(folder)
        let manifest = try folder.at("manifest.json").read(Manifest.self)
        let required = manifest.version == 1 ? legacy : fixed
        guard [1,2].contains(manifest.version), manifest.files.count + 1 == paths.count,
              Set(manifest.files.map(\.path)) == Set(paths).subtracting(["manifest.json"]),
              required.isSubset(of:paths) else { throw invalid }
        for file in manifest.files {
            guard try Record(file.path,in:folder,cancellable:cancellable) == file else { throw invalid }
        }
        var c = try folder.at("metadata.json").read(Clip.self)
        c.comments = try folder.at("comments.json").read([Comment].self)
        try validate(c)
        guard c.id == manifest.snapshot, c.original == manifest.source, c.results == manifest.results,
              manifest.scope.fetched == c.comments.count,
              Set(paths) == required.union(c.assets.compactMap(\.path)),
              try c.assets.allSatisfy({ a in
                  guard let path = a.path else { return true }
                  if path.hasSuffix(".svg") {
                      guard a.role.picture, a.type == "image/svg+xml", isStaticVector(folder.at(path)) else { return false }
                  }
                  return try folder.at(path).bytes == a.size
              }) else { throw invalid }
        return c
    }
    public static func zip(_ folder: URL, to url: URL) throws {
        _ = try check(folder)
        let archive = try Archive(url:url, accessMode:.create)
        for name in try inventory(folder).sorted() {
            try Task.checkCancellation()
            try archive.addEntry(with:name, relativeTo:folder)
        }
    }

    public static func unpack(_ zip: URL, to folder: URL) throws -> Clip {
        guard try zip.bytes <= 900 << 20, !fm.fileExists(atPath:folder.path) else { throw invalid }
        try folder.at("assets").mkdir()
        var success = false
        defer { if !success { try? fm.removeItem(at:folder) } }
        let archive = try Archive(url:zip, accessMode:.read)
        var names = Set<String>(), total = 0
        for entry in archive {
            let name = entry.path
            guard names.count < 262, valid(name), names.insert(name).inserted, entry.type == .file,
                  entry.uncompressedSize <= UInt64(limit(name)) else { throw invalid }
            let target = folder.at(name)
            guard fm.createFile(atPath:target.path,contents:nil) else { throw invalid }
            let handle = try FileHandle(forWritingTo:target)
            defer { try? handle.close() }
            var written = 0
            let crc = try archive.extract(entry) { data in
                try Task.checkCancellation()
                written += data.count
                total += data.count
                guard written <= entry.uncompressedSize, total <= 850 << 20 else { throw invalid }
                try handle.write(contentsOf:data)
            }
            guard written == entry.uncompressedSize, crc == entry.checksum else { throw invalid }
        }
        let clip = try validated(folder,cancellable:true)
        success = true
        return clip
    }
}
