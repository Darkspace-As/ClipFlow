import Foundation
import Intake
import ZIPFoundation

/// Paragraph identities are relative to one immutable snapshot. Never reuse
/// a rendered or shortened card for the reader, clipboard or printable text.
public struct ReadingDocument: Sendable {
    public struct Block: Identifiable, Sendable {
        public let id: Int
        public let raw: String
        public let heading: Int
        public let code: Bool
        public let imagePath: String?

        public var text: String {
            heading == 0 ? raw : String(raw.dropFirst(heading)).trimmingCharacters(in: .whitespaces)
        }

        public func plain(links: Bool) -> String {
            if code { return raw }
            return text.replacing(#/(!?)\[([^\]\n]*)\]\(([^)\n]+)\)/#) { match in
                let name = String(match.2)
                if match.1 == "!" { return name.isEmpty ? "〔图片〕" : "〔图片 · " + name + "〕" }
                return links ? name + " (" + match.3 + ")" : name
            }
        }
    }

    public let blocks: [Block]

    public static func layout(_ text:String) async throws -> ReadingDocument {
        try Task.checkCancellation()
        let work = Task.detached(priority:.userInitiated) { ReadingDocument(text) }
        let document = await withTaskCancellationHandler {
            await work.value
        } onCancel: { work.cancel() }
        try Task.checkCancellation()
        return document
    }

    public init(_ markdown: String) {
        var result: [Block] = []
        var lines: [String] = []
        var fence: String?
        func append(_ raw: String, heading: Int = 0, code: Bool = false) {
            let path = code ? nil : raw.wholeMatch(of: #/!\[[^\]\n]*\]\((assets/[0-9]+\.[a-zA-Z0-9]+)\)/#).map { String($0.1) }
            result.append(Block(id: result.count, raw: raw, heading: heading, code: code, imagePath: path))
        }
        func flush() {
            if !lines.isEmpty { append(lines.joined(separator: "\n"), code: fence != nil) }
            lines.removeAll(keepingCapacity: true)
        }
        for line in markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let stripped = line.trimmingCharacters(in: .whitespaces)
            if let marker = fence {
                lines.append(line)
                if stripped.hasPrefix(marker), stripped.allSatisfy({ $0 == marker.first }) {
                    flush()
                    fence = nil
                }
            } else if stripped.hasPrefix("~~~") || stripped.hasPrefix("```") {
                flush()
                fence = String(stripped.prefix(while: { $0 == stripped.first }))
                lines.append(line)
            } else if stripped.isEmpty {
                flush()
            } else if let match = stripped.firstMatch(of: #/^(#{1,6})\s+/#) {
                flush()
                append(stripped, heading: match.1.count)
            } else if stripped.contains("](assets/"), !line.contains("`"), !line.contains("\\![") {
                // A paragraph may include adjacent images and text. Only local
                // references become image blocks. Do not load remote URLs.
                var start = line.startIndex
                for match in line.matches(of:#/!\[[^\]\n]*\]\(assets/[0-9]{1,4}\.[a-zA-Z0-9]{1,6}\)/#) {
                    let before = String(line[start..<match.range.lowerBound])
                    if !before.trimmingCharacters(in:.whitespaces).isEmpty { lines.append(before) }
                    flush()
                    append(String(line[match.range]))
                    start = match.range.upperBound
                }
                let tail = String(line[start...])
                if !tail.trimmingCharacters(in:.whitespaces).isEmpty { lines.append(tail) }
            } else {
                lines.append(line)
            }
        }
        flush()
        blocks = result
    }

    /// Keep user files and gallery-only media visible when the body also
    /// contains text. Inline images, comments and site decorations stay separate.
    public func extraMedia(in assets:[Asset]) -> [Asset] {
        let inline = Set(blocks.compactMap(\.imagePath))
        return assets.filter { asset in
            guard let path = asset.path, asset.result == .saved, !inline.contains(path) else { return false }
            return [.image,.screenshot,.video].contains(asset.role)
        }.sorted { $0.order < $1.order }
    }

    static func localizeImages(_ markdown:String,paths:[String:String], linkOnly:Set<String> = []) -> String {
        guard !paths.isEmpty || !linkOnly.isEmpty else { return markdown }
        return rewriteImages(markdown) { label,address in
            if let path = paths[address] { return "![\(label)](\(path))" }
            if linkOnly.contains(address) { return remoteImage(label,address) }
            return nil
        }
    }

    private static func remoteImage(_ label:String,_ address:String) -> String {
        let suffix = label.isEmpty ? "" : " · \(label)"
        return "[远程图片\(suffix)](\(address))"
    }

    /// Resolve references against the explicit selection only. No directory
    /// traversal, implicit reads of neighboring files or network requests.
    static func importImages(_ markdown:String, selected:[String:String]) -> (body:String, missing:Int, remote:Int) {
        var missing = 0, remote = 0
        let body = rewriteImages(markdown) { label,raw in
            var name = raw.trimmingCharacters(in:.whitespaces)
            if name.hasPrefix("<"), name.hasSuffix(">") { name = String(name.dropFirst().dropLast()) }
            if let url = URL(string:name), url.web {
                remote += 1
                return remoteImage(label,url.absoluteString)
            }
            name = (name.removingPercentEncoding ?? name).precomposedStringWithCanonicalMapping
            if name.hasPrefix("./") { name.removeFirst(2) }
            if name.hasPrefix("assets/") { name.removeFirst(7) }
            if !name.contains("/"), !name.contains("\\"), !name.contains(":"), let path = selected[name] {
                return "![\(label)](\(path))"
            }
            missing += 1
            return label.isEmpty ? "〔图片未匹配〕" : "〔图片未匹配 · \(label)〕"
        }
        return (body,missing,remote)
    }

    private static func rewriteImages(_ markdown:String, replace:(String,String) -> String?) -> String {
        guard markdown.contains("![") else { return markdown }
        var fence:String?
        return markdown.components(separatedBy:"\n").map { line in
            let stripped = line.trimmingCharacters(in:.whitespaces)
            if let marker = fence {
                if stripped.hasPrefix(marker), stripped.allSatisfy({ $0 == marker.first }) { fence = nil }
                return line
            }
            if stripped.hasPrefix("~~~") || stripped.hasPrefix("```") {
                fence = String(stripped.prefix(while:{ $0 == stripped.first }))
                return line
            }
            guard line.contains("![") else { return line }
            var result = "", start = line.startIndex, ticks = 0
            for match in line.matches(of:#/!\[[^\]\n]*\]\(/#) {
                guard match.range.lowerBound >= start else { continue }
                let before = line[start..<match.range.lowerBound]
                var run = 0
                for character in before {
                    if character == "`" { run += 1; continue }
                    if run > 0 && (ticks == 0 || ticks == run) { ticks = ticks == 0 ? run : 0 }
                    run = 0
                }
                if run > 0 && (ticks == 0 || ticks == run) { ticks = ticks == 0 ? run : 0 }
                result += before
                start = match.range.lowerBound
                guard !before.hasSuffix("\\"), ticks == 0 else { continue }
                var depth = 0
                for pos in line[match.range.upperBound...].indices {
                    if line[pos] == "(" { depth += 1 }
                    if line[pos] == ")" {
                        if depth == 0 {
                            let address = String(line[match.range.upperBound..<pos])
                            let label = String(line[match.range].dropFirst(2).dropLast(2))
                            if let replacement = replace(label,address) {
                                result += replacement
                                start = line.index(after:pos)
                            }
                            break
                        }
                        depth -= 1
                    }
                }
            }
            return result + line[start...]
        }.joined(separator:"\n")
    }

    public func matching(_ query: String) -> [Block] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if term.isEmpty { return blocks.filter { $0.heading > 0 } }
        return blocks.filter { $0.raw.localizedCaseInsensitiveContains(term) }
    }

    public func plain(links: Bool) -> String {
        blocks.map { $0.plain(links: links) }.joined(separator: "\n\n")
    }

    public func progress(at index: Int?) -> Double {
        guard let index, !blocks.isEmpty else { return 0 }
        return min(1, max(0, (Double(index) + 1) / Double(blocks.count)))
    }
}

/// Only fields changed in this editor can be written. Explicit conflicts are
/// resolved by reopening the current value, never by overwriting a stale copy.
public struct ReadingEdits: Equatable {
    public var title: String
    public var author: String
    public var cardDescription: String
    public var coverAssetID: UUID?
    public var body: String
    public var notes: String
    public var highlights: String
    public var tags: String
    public var folder: String

    public init(_ clip: Clip) {
        title = clip.displayTitle
        author = clip.displayAuthor ?? ""
        cardDescription = clip.personal.cardDescription ?? ""
        coverAssetID = clip.personal.coverAssetID
        body = clip.displayBody
        notes = clip.personal.notes
        highlights = clip.personal.highlights
        tags = clip.personal.tags
        folder = clip.personal.collection
    }

    public func apply(to current: inout Personal, original clip: Clip, now: Date = Date()) throws {
        let base = ReadingEdits(clip)
        guard self != base else { return }
        var next = current
        let conflict = Problem("这项内容已在其他窗口修改。请先复制本次修改，再重新打开编辑。")
        for (source, target) in [(\ReadingEdits.notes, \Personal.notes), (\.highlights, \.highlights),
                                 (\.tags, \.tags), (\.folder, \.collection)] {
            let old = base[keyPath: source], new = self[keyPath: source]
            if new == old { continue }
            guard current[keyPath: target] == old || current[keyPath: target] == new else { throw conflict }
            next[keyPath: target] = new
        }
        if title != base.title {
            guard current.titleOverride == clip.personal.titleOverride else { throw conflict }
            guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw Problem("请填写标题。")
            }
            next.titleOverride = title == clip.title ? nil : title
        }
        if author != base.author {
            guard current.authorOverride == clip.personal.authorOverride else { throw conflict }
            next.authorOverride = author == (clip.author ?? "") ? nil : author
        }
        if cardDescription != base.cardDescription {
            guard current.cardDescription == clip.personal.cardDescription else { throw conflict }
            next.cardDescription = cardDescription.blankNil
        }
        if coverAssetID != base.coverAssetID {
            guard current.coverAssetID == base.coverAssetID else { throw conflict }
            if let coverAssetID, !clip.localImages.contains(where:{ $0.id == coverAssetID }) {
                throw Problem("所选封面在本版本没有可用原件，请重新选择。")
            }
            next.coverAssetID = coverAssetID
        }
        if body != base.body {
            guard current.bodyOverride == clip.personal.bodyOverride,
                  current.bodySnapshot == clip.personal.bodySnapshot else { throw conflict }
            if let owner = current.bodySnapshot, owner != clip.id, current.bodyOverride != nil {
                throw Problem("已有其他版本的人工正文。请切换到该版本后再编辑。")
            }
            let paths = Set(clip.assets.compactMap(\.path))
            for match in body.matches(of: #/\]\((assets/[^)]*)\)/#) where !paths.contains(String(match.1)) {
                throw Problem("正文引用了当前版本里不存在的附件，请检查 assets 路径。")
            }
            next.bodyOverride = body == clip.markdown ? nil : body
            next.bodySnapshot = next.bodyOverride == nil ? nil : clip.id
        }
        next.editedAt = now
        current = next
    }
}

/// An image sequence is an export, never accepted as a ClipFlow backup.
public enum ReadingImageSequence {
    public static func zip(_ parts: [URL], to destination: URL) throws {
        guard !parts.isEmpty, destination.isFileURL, !FileManager.default.fileExists(atPath: destination.path) else {
            throw Problem("没有可导出的图片，或输出路径已存在。")
        }
        let archive = try Archive(url: destination, accessMode: .create)
        for (index, file) in parts.enumerated() {
            try Task.checkCancellation()
            guard file.isFileURL, file.pathExtension == "png" else { throw Problem("图片格式错误。") }
            try archive.addEntry(with: String(format: "%04d.png", index + 1), fileURL: file)
        }
    }
}
