import Foundation
import SwiftSoup

/// Only the object for the current public mobile share page. Never evaluate script,
/// retain the router payload, or read playback URLs, audio or request credentials.
struct DouyinShare {
    let text: String?
    let author: String?
    let handle: String?
    let profile: String?
    let published: Date?
    let images: [String]
    let cover: String?
    let avatar: String?
    let video: Bool
    let total: Int?
    let comments: [Comment]

    init?(_ doc: Document, url: URL, id: String, includeComments: Bool) {
        guard ["www.iesdouyin.com","iesdouyin.com"].contains(url.host?.lowercased()),
              ["share","video",id] == Array(url.pathComponents.dropFirst())
                || ["share","note",id] == Array(url.pathComponents.dropFirst()),
              let scripts = try? doc.select("script:not([src])") else { return nil }
        video = url.pathComponents[2] == "video"
        let key = video ? "video_(id)/page" : "note_(id)/page"
        var match: (JSON,JSON)?
        for script in scripts {
            var raw = script.data().trimmingCharacters(in:.whitespacesAndNewlines)
            guard raw.utf8.count <= 2 << 20, raw.hasPrefix("window._ROUTER_DATA") else { continue }
            raw = String(raw.dropFirst("window._ROUTER_DATA".count)).trimmingCharacters(in:.whitespacesAndNewlines)
            guard raw.first == "=" else { continue }
            raw.removeFirst()
            if raw.last == ";" { raw.removeLast() }
            guard let envelope = try? JSONSerialization.jsonObject(with:Data(raw.utf8)) as? JSON,
                  let routes = envelope["loaderData"] as? JSON, let route = routes[key] as? JSON,
                  route.str("itemId") == id, let result = route["videoInfoRes"] as? JSON,
                  result.int("status_code") == 0, let items = result["item_list"] as? [JSON],
                  let item = items.first(where:{ $0.str("aweme_id") == id }) else { continue }
            match = (route,item)
            break
        }
        guard let (route,item) = match else { return nil }
        let user = item["author"] as? JSON ?? [:]
        author = user.str("nickname").blankNil
        handle = user.str("unique_id").blankNil
        let uid = user.str("sec_uid")
        profile = uid.wholeMatch(of:#/[a-zA-Z0-9_-]{8,200}/#) == nil ? nil : "https://www.douyin.com/user/" + uid
        text = item.str("desc").blankNil
        published = Self.time(item.int("create_time"))
        total = (item["statistics"] as? JSON)?.int("comment_count").flatMap { $0 >= 0 ? $0 : nil }

        func image(_ raw: Any?) -> String? {
            let list = (raw as? JSON)?["url_list"] as? [String] ?? []
            return list.first { str in
                guard let u = URL(string:str), u.web, u.scheme == "https" else { return false }
                return !["mp4","mov","mp3","m3u8","m4a"].contains(u.pathExtension.lowercased())
            }
        }
        images = (item["images"] as? [JSON] ?? []).compactMap(image)
        cover = image((item["video"] as? JSON)?["cover"])
        avatar = image(user["avatar_medium"]) ?? image(user["avatar_thumb"])
        var rows: [Comment] = []
        if includeComments, let page = route["commentListData"] as? JSON,
           (page.int("status_code") ?? (page["status_code"] as? JSON)?.int("StatusCode")) == 0 {
            for entry in (page["comments"] as? [JSON] ?? []).prefix(500) {
                guard entry.str("aweme_id") == id, let cid = entry.str("cid").blankNil, cid != "0",
                      let text = entry.str("text").blankNil else { continue }
                let parent = entry.str("reply_id").blankNil
                let time = Self.time(entry.int("createTime") ?? entry.int("create_time"))
                var comment = Comment(id:cid,parent:parent == "0" || parent == cid ? nil : parent,
                    author:(entry["user"] as? JSON)?.str("nickname").blankNil,content:text,
                    time:time.map { ISO8601DateFormatter().string(from:$0) },source:url.absoluteString)
                comment.likes = entry.int("digg_count")
                comment.replies = entry.int("reply_comment_total")
                rows.append(comment)
            }
        }
        comments = rows
    }

    private static func time(_ seconds: Int?) -> Date? {
        guard let seconds, (1...4_102_444_800).contains(seconds) else { return nil }
        return Date(timeIntervalSince1970:TimeInterval(seconds))
    }
}
