import Foundation
import SwiftSoup

/// Public server-rendered mobile note. Read only the active note and its own
/// displayed image/author fields. No script execution, route state or media streams.
struct RedNote {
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
        let marker = "window.__SETUP_SERVER_STATE__"
        guard let scripts = try? doc.select("script:not([src])") else { return nil }
        var pair: (JSON, JSON)?
        for script in scripts {
            let raw = script.data().trimmingCharacters(in:.whitespacesAndNewlines)
            guard raw.utf8.count < 2 << 20, raw.hasPrefix(marker) else { continue }
            var value = raw.dropFirst(marker.count).trimmingCharacters(in:.whitespacesAndNewlines)
            guard value.first == "=" else { continue }
            value.removeFirst()
            if value.last == ";" { value.removeLast() }
            guard let obj = try? JSONSerialization.jsonObject(with:Data(value.utf8)) as? JSON,
                  let page = obj["LAUNCHER_SSR_STORE_PAGE_DATA"] as? JSON,
                  let note = page["noteData"] as? JSON, note.str("noteId") == id else { continue }
            pair = (page,note)
            break
        }
        guard let (page,note) = pair else { return nil }
        func time(_ raw: Int?) -> Date? {
            guard let raw, (1_000_000_000_000...4_102_444_800_000).contains(raw) else { return nil }
            return Date(timeIntervalSince1970:Double(raw)/1000)
        }
        let user = note["user"] as? JSON
        title = note.str("title").blankNil
        body = note.str("desc").blankNil
        author = user?.str("nickName").blankNil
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
            let base = image.str("url").blankNil ?? image.str("urlDefault").blankNil
            guard preferLarge else { return base }
            var choice = base
            var best = max(0,image.int("width") ?? 0)
            if let base, let (width,url) = widths[base], width > best { best = width; choice = url }
            for variant in image["infoList"] as? [JSON] ?? [] {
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
        more = block["hasMore"] as? Bool == true
        var rows: [Comment] = []
        func read(_ row: JSON, parent: String?, depth: Int) {
            guard depth < 12, rows.count < 1000, row.str("noteId") == id,
                  row.int("status") == 0, let key = row.str("id").blankNil, key != "0" else { return }
            let base = source.flatMap { URL(string:$0) }
            let pictures = (row["pictures"] as? [JSON] ?? []).compactMap {
                PageAdapter.forURL(base).replyImage($0.str("url").blankNil,base:base)
            }
            let text = row.str("content").blankNil ?? ""
            if !text.isEmpty || !pictures.isEmpty {
                let target = row["targetComment"] as? JSON
                let otherNote = target?.str("noteId").blankNil
                let to = otherNote == nil || otherNote == id ? target?.str("id").blankNil : nil
                let ref = to == "0" || to == key ? parent : to ?? parent
                let stamp = time(row.int("time")).map { ISO8601DateFormatter().string(from:$0) }
                var comment = Comment(id:key,parent:ref,author:(row["user"] as? JSON)?.str("nickname").blankNil,
                                      content:text,time:stamp,source:source)
                if let to, to != key, to != "0" { comment.directTarget = true }
                if !pictures.isEmpty { comment.pendingPictures = pictures }
                comment.likes = row.int("likeCount")
                comment.replies = row.int("subCommentCount")
                rows.append(comment)
            }
            for child in row["subComments"] as? [JSON] ?? [] {
                read(child,parent:key,depth:depth+1)
            }
        }
        if includeComments {
            for row in block["comments"] as? [JSON] ?? [] { read(row,parent:nil,depth:0) }
        }
        comments = rows
    }
}
