import Foundation
import SwiftSoup
import Intake

public enum ShelfSort:String,CaseIterable,Codable {
    case recent = "最近收藏", first = "首次收藏", published = "原帖时间", title = "标题", changed = "最近修改"
}

public enum Grouping:Hashable,Codable {
    case folder(String), tag(String), author(String), platform(String), type(String), album(String), space(String)
    case unread, unsorted, untagged, starred, archived, hidden, trash, images, excerpts, failures

    public var title:String {
        switch self {
        case .folder(let s), .tag(let s), .author(let s), .platform(let s), .type(let s), .album(let s), .space(let s): return s
        case .unread: return "未读"
        case .unsorted: return "未归类"
        case .untagged: return "无标签"
        case .starred: return "星标"
        case .archived: return "已归档"
        case .hidden: return "已隐藏"
        case .trash: return "回收站"
        case .images: return "图库"
        case .excerpts: return "摘录"
        case .failures: return "待补全"
        }
    }

    public func includes(_ clip:Clip) -> Bool {
        switch self {
        case .folder(let x): return clip.personal.collection == x || clip.personal.collection.hasPrefix(x + "/")
        case .tag(let x): return clip.tagNames.contains { $0 == x || $0.hasPrefix(x + "/") }
        case .author(let x): return clip.displayAuthor == x
        case .platform(let x): return clip.platform == x
        case .type(let x): return clip.category == x
        case .album(let x): return clip.personal.albums?.contains(x) == true
        case .space(let x): return clip.personal.space == x
        case .unread: return clip.personal.readAt == nil
        case .unsorted: return ["","默认收藏"].contains(clip.personal.collection)
        case .untagged: return clip.tagNames.isEmpty
        case .starred: return clip.isStarred
        case .archived: return clip.isArchived
        case .hidden: return clip.personal.hidden == true
        case .trash: return clip.isTrashed
        case .images: return clip.localImages.count > 0
        case .excerpts: return !clip.personal.highlights.isEmpty || !clip.personal.notes.isEmpty
        case .failures: return clip.bodyResult == .failed || clip.bodyResult == .partial || !clip.failedPictures.isEmpty
        }
    }
}

public extension Clip {
    var localImages:[Asset] {
        assets.filter { $0.path != nil && $0.result == .saved && [.cover,.image,.screenshot,.thumbnail].contains($0.role) }
    }
    /// A personal cover affects presentation only. Do not fall back to another
    /// version's path, which may point at unrelated bytes in this snapshot.
    var chosenCover:Asset? {
        guard let id = personal.coverAssetID else { return nil }
        return localImages.first { $0.id == id }
    }
    var cardImages:[Asset] {
        var ordered = localImages
        if let id = personal.coverAssetID, let index = ordered.firstIndex(where:{ $0.id == id }), index > 0 {
            let first = ordered.remove(at:index)
            ordered.insert(first,at:0)
        }
        return ordered
    }
    func cardText(_ count:Int) -> String {
        let text = personal.cardDescription ?? displayBody
        return String(text.prefix(max(0,min(count,2000)))).replacingOccurrences(of:"\n",with:" ")
    }
    static func catalog(_ clips:[Clip], folder:Grouping? = nil, filters:[Grouping] = [], search:String = "",
                        archived:Bool = false, extra:Set<UUID> = [], order:ShelfSort = .recent, anyFilter:Bool = false) -> [Clip] {
        let terms = search.split(whereSeparator:\.isWhitespace).map(String.init)
        return Dictionary(grouping:clips,by:\.item).values.compactMap { versions -> Clip? in
            guard let c = preferred(versions), c.isTrashed == (folder == .trash),
                  folder == .trash || folder == .hidden || c.personal.hidden != true,
                  archived || folder == .archived || folder == .trash || folder == .hidden || !c.isArchived,
                  folder?.includes(c) != false, (filters.isEmpty || (anyFilter ? filters.contains(where:{ $0.includes(c) }) : filters.allSatisfy({ $0.includes(c) }))) else { return nil }
            if terms.isEmpty || extra.contains(c.item) { return c }
            return preferred(versions.filter { row in terms.allSatisfy { row.matches($0) } })
        }.sorted { a,b in
            let left:Date, right:Date
            switch order {
            case .recent: left = a.lastSaved; right = b.lastSaved
            case .first: left = a.firstSaved; right = b.firstSaved
            case .published: left = a.published ?? .distantPast; right = b.published ?? .distantPast
            case .changed: left = a.personal.editedAt ?? a.lastSaved; right = b.personal.editedAt ?? b.lastSaved
            case .title:
                let cmp = a.displayTitle.localizedStandardCompare(b.displayTitle)
                return cmp == .orderedSame ? a.item.uuidString < b.item.uuidString : cmp == .orderedAscending
            }
            return left == right ? a.item.uuidString < b.item.uuidString : left > right
        }
    }
}

public enum CaptureRoute:Equatable {
    case open(UUID), search(String), add(String)

    public static func parse(_ url:URL, enabled:Bool, token:String?) -> Self? {
        guard enabled, url.scheme == "clipflow", url.user == nil, url.password == nil,
              url.port == nil, url.fragment == nil, url.path.isEmpty,
              url.absoluteString.utf8.count <= 8192,
              let parts = URLComponents(url:url,resolvingAgainstBaseURL:false),
              let pairs = parts.queryItems, Set(pairs.map(\.name)).count == pairs.count else { return nil }
        func get(_ name:String) -> String? { pairs.first { $0.name == name }?.value?.blankNil }
        switch url.host {
        case "open":
            if let key = get("id"), let id = UUID(uuidString:key) { return .open(id) }
        case "search":
            if let text = get("q") { return .search(text) }
        case "add":
            guard let key = token, !key.isEmpty, get("token") == key, let text = get("url"),
                  let address = URL(string:text), PublicWeb.allowed(address) else { return nil }
            return .add(text)
        default: break
        }
        return nil
    }
}

public enum LinkList {
    public static func parse(_ text:String, bookmarks:Bool) throws -> [String] {
        guard text.utf8.count <= 5 << 20 else { throw Problem("书签文件超过 5 MiB，请分批导入。") }
        let links:[String]
        if bookmarks {
            let doc = try SwiftSoup.parse(text)
            try doc.select("script,style,template,iframe,noscript").remove()
            links = try doc.select("a[href]").compactMap { $0.field("href") }
        } else { links = Inbox.links(text) }
        var seen = Set<String>()
        let result = links.filter { raw in
            guard let url = URL(string:raw), url.web, seen.insert(raw).inserted else { return false }
            return true
        }
        guard !result.isEmpty, result.count <= 500 else { throw Problem("请选择含 1 至 500 个有效网址的文件。") }
        return result
    }
}
