import Foundation
import SwiftSoup

/// Public server-rendered mobile note. Read only the active note and its own
/// displayed image/author fields. No script execution, route state or media streams.
struct RedNote {
    /// Expanded or saved HTML can place the thread alongside the post. A
    /// nearby recommendation or a standalone reply component cannot establish
    /// ownership by position. Keep only sections carrying this exact note ID.
    static func scopeComments(_ scope:Element,id:String) throws {
        if let parent = scope.parent() {
            let lists = ["comments-container","comment-list","comment-pagination","reply-pagination"]
            for child in parent.children().array() where child !== scope && child.field("data-note-id") == id &&
                lists.contains(where:child.hasClass) {
                try scope.appendChild(child)
            }
        }
        for node in try scope.select("[data-note-id]").array().reversed() where node !== scope {
            if let other = node.field("data-note-id"), other != id { try node.remove() }
        }
    }

    let title: String?
    let body: String?
    let author: String?
    let userID: String?
    let avatar: String?
    let published: Date?
    let edited: Date?
    let images: [String]
    let total: Int?
    let more: Bool
    let comments: [Comment]

    init?(_ doc: Document, id: String, source: String?, includeComments: Bool, preferLarge:Bool = false) {
        guard let scripts = try? doc.select("script:not([src])") else { return nil }
        var pair: (JSON, JSON)?
        for script in scripts {
            let raw = script.data().trimmingCharacters(in:.whitespacesAndNewlines)
            guard raw.utf8.count < 2 << 20 else { continue }
            if let state = Self.envelope(raw,marker:"window.__SETUP_SERVER_STATE__"),
               let page = state["LAUNCHER_SSR_STORE_PAGE_DATA"] as? JSON,
               let note = page["noteData"] as? JSON, note.str("noteId") == id {
                pair = (page,note)
                break
            }
            // Desktop exports can contain recommendations and multiple open
            // notes. Both the route and the inner ID must identify this page.
            guard pair == nil, let state = Self.envelope(raw,marker:"window.__INITIAL_STATE__"),
                  let store = state["note"] as? JSON,
                  store.str("currentNoteId").blankNil.map({ $0 == id }) ?? true,
                  let details = store["noteDetailMap"] as? JSON,
                  let entry = details[id] as? JSON, let note = entry["note"] as? JSON,
                  note.str("noteId") == id else { continue }
            let thread = entry["comments"] as? JSON ?? [:]
            var block:JSON = ["comments":thread["list"] as? [JSON] ?? []]
            if let more = thread["hasMore"] as? Bool { block["hasMore"] = more }
            if let count = thread.int("commentCount"), count >= 0 { block["commentCount"] = count }
            pair = (["commentData":block],note)
        }
        guard let (page,note) = pair else { return nil }
        func time(_ raw: Int?) -> Date? {
            guard let raw, (1_000_000_000_000...4_102_444_800_000).contains(raw) else { return nil }
            return Date(timeIntervalSince1970:Double(raw)/1000)
        }
        let user = note["user"] as? JSON
        title = note.str("title").blankNil
        body = note.str("desc").blankNil
        author = user?.str("nickName").blankNil ?? user?.str("nickname").blankNil
        userID = user?.str("userId").blankNil
        avatar = user?.str("avatar").blankNil
        published = time(note.int("time"))
        let modified = time(note.int("lastUpdateTime"))
        edited = modified == published ? nil : modified
        // Only accept variants explicitly attached to the same image. Never
        // reconstruct a URL, strip signed query fields, or assume original quality.
        var widths:[String:(Int,String)] = [:]
        if preferLarge, let tags = try? doc.select("img[src][srcset]") {
            for image in tags {
                guard let src = image.field("src"), let candidates = image.field("srcset") else { continue }
                for entry in candidates.split(separator:",") {
                    let parts = entry.split(whereSeparator:\.isWhitespace)
                    guard parts.count == 2, parts[1].last == "w", let w = Int(parts[1].dropLast()),
                          (1...32000).contains(w), w > (widths[src]?.0 ?? 0),
                          let url = URL(string:String(parts[0])), PublicWeb.allowed(url) else { continue }
                    widths[src] = (w,url.absoluteString)
                }
            }
        }
        images = (note["imageList"] as? [JSON] ?? []).compactMap { image in
            let variants = image["infoList"] as? [JSON] ?? []
            let detail = variants.first { $0.str("imageScene") == "H5_DTL" }
            let base = image.str("url").blankNil ?? image.str("urlDefault").blankNil ?? detail?.str("url").blankNil
            guard preferLarge else { return base }
            var choice = base
            var best = max(0,image.int("width") ?? 0)
            if let base, let (width,url) = widths[base], width > best { best = width; choice = url }
            for variant in variants {
                guard let width = variant.int("width"), width > best, width <= 32_000,
                      let address = URL(string:variant.str("url")), PublicWeb.allowed(address) else { continue }
                best = width
                choice = address.absoluteString
            }
            return choice
        }
        let block = page["commentData"] as? JSON ?? [:]
        let count = block.int("commentCount") ?? (note["interactInfo"] as? JSON)?.int("commentCount")
        total = count.flatMap { $0 >= 0 ? $0 : nil }
        var additional = block["hasMore"] as? Bool == true
        var rows: [Comment] = []
        func read(_ row: JSON, parent: String?, depth: Int) -> String? {
            guard depth < 12, rows.count < 1000 else { additional = true; return nil }
            guard row.str("noteId") == id, row.int("status") == 0,
                  let key = row.str("id").blankNil, key != "0" else { return nil }
            let base = source.flatMap { URL(string:$0) }
            let pictures = (row["pictures"] as? [JSON] ?? []).compactMap {
                PageAdapter.forURL(base).replyImage($0.str("url").blankNil,base:base)
            }
            let text = row.str("content").blankNil ?? ""
            let accepted = !text.isEmpty || !pictures.isEmpty
            if accepted {
                let target = row["targetComment"] as? JSON
                let otherNote = target?.str("noteId").blankNil
                let to = otherNote == nil || otherNote == id ? target?.str("id").blankNil : nil
                let ref = to == "0" || to == key ? parent : to ?? parent
                let stamp = time(row.int("time")).map { ISO8601DateFormatter().string(from:$0) }
                let user = row["user"] as? JSON
                let author = user?.str("nickname").blankNil ?? user?.str("nickName").blankNil
                var comment = Comment(id:key,parent:ref,author:author,
                                      content:text,time:stamp,source:source)
                if let to, to != key, to != "0" { comment.directTarget = true }
                if !pictures.isEmpty { comment.pendingPictures = pictures }
                comment.likes = row.int("likeCount").flatMap { $0 >= 0 ? $0 : nil }
                comment.replies = row.int("subCommentCount").flatMap { $0 >= 0 ? $0 : nil }
                rows.append(comment)
            }
            // A repeated or unavailable row is not an additional captured reply.
            var children = Set<String>()
            for child in row["subComments"] as? [JSON] ?? [] {
                if let childID = read(child,parent:key,depth:depth+1), childID != key { children.insert(childID) }
            }
            if let count = row.int("subCommentCount"), count > children.count { additional = true }
            return accepted ? key : nil
        }
        if includeComments {
            var roots = Set<String>()
            for row in block["comments"] as? [JSON] ?? [] {
                if let key = read(row,parent:nil,depth:0) { roots.insert(key) }
            }
            // The mobile page can report a separate count for first-level
            // comments. It is neither the all-level total nor a page cursor.
            if let reported = block.int("commentCountL1"), reported > roots.count { additional = true }
        }
        more = additional
        comments = rows
    }

    /// Accept a single JSON assignment. Some page serializers use the
    /// JavaScript literal undefined for a missing value. Only replace the
    /// unquoted token. Reject executable suffixes and all other expressions.
    private static func envelope(_ source:String,marker:String) -> JSON? {
        guard source.hasPrefix(marker) else { return nil }
        var raw = source.dropFirst(marker.count).trimmingCharacters(in:.whitespacesAndNewlines)
        guard raw.first == "=" else { return nil }
        raw.removeFirst()
        if raw.last == ";" { raw.removeLast() }
        var data = Data(raw.utf8)
        if raw.contains("undefined") {
            let bytes = Array(raw.utf8)
            let missing = Array("undefined".utf8)
            var i = 0, quoted = false, escaped = false
            data.removeAll(keepingCapacity:true)
            while i < bytes.count {
                let b = bytes[i]
                if escaped { escaped = false }
                else if quoted && b == 92 { escaped = true }
                else if b == 34 { quoted.toggle() }
                else if !quoted, b == 117, bytes[i...].starts(with:missing) {
                    data.append(contentsOf:"null".utf8)
                    i += missing.count
                    continue
                }
                data.append(b)
                i += 1
            }
        }
        return try? JSONSerialization.jsonObject(with:data) as? JSON
    }
}
