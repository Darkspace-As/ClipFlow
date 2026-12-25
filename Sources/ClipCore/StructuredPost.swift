import Foundation
import SwiftSoup

/// Interpret published schema.org descriptions as data. No page script is evaluated.
struct StructuredPost {
    var data:JSON = [:]
    init(_ document:Document, source:URL? = nil) throws {
        let types = Set(["Article","NewsArticle","BlogPosting","SocialMediaPosting","DiscussionForumPosting","VideoObject","TechArticle",
                         "ReportageNewsArticle","Question","Answer","Review","Book","Movie","TVSeries",
                         "CreativeWork","Product","MusicAlbum","MusicRecording","MusicPlaylist","PodcastSeries",
                         "PodcastEpisode","AudioObject","VisualArtwork","VideoGame","ImageObject","SoftwareApplication",
                         "Restaurant","Hotel","Place","TouristAttraction","SportsEvent","LocalBusiness","LandmarksOrHistoricalBuildings"])
        for node in try document.select("script[type='application/ld+json']") {
            let raw = try node.html()
            guard raw.utf8.count < 1 << 20, let object = try? JSONSerialization.jsonObject(with:Data(raw.utf8)) else { continue }
            let rows = object as? [JSON] ?? (object as? JSON).map { [$0] } ?? []
            for row in rows {
                let graph = [row] + (row["@graph"] as? [JSON] ?? [])
                for candidate in graph {
                    let post = candidate["mainEntity"] as? JSON ?? candidate
                    let names = post["@type"] as? [String] ?? [post.str("@type")]
                    if let type = names.first(where:types.contains) {
                        // A graph commonly puts the publisher's logo before its article.
                        if type == "ImageObject" && graph.count > 1 { continue }
                        if type == "Review", let site = PlatformRegistry.match(source),
                           ["ebay","etsy","yelp","imdb","tripadvisor","trakt"].contains(site.id) { continue }
                        if let source, let site = PlatformRegistry.match(source),
                           Self.scoped.contains(site.id), let raw = post.str("url").blankNil {
                            let adapter = PageAdapter.forURL(source)
                            guard let target = URL(string:raw,relativeTo:source)?.absoluteURL,
                                  PlatformRegistry.match(target)?.id == site.id else { continue }
                            if let expected = adapter.contentID(source) {
                                guard adapter.contentID(target) == expected else { continue }
                            } else if source.path != target.path { continue }
                        }
                        data = post
                        return
                    }
                }
            }
        }
    }
    private static let scoped:Set<String> = [
        "ebay","etsy","tripadvisor","google-maps","yelp","alltrails","imdb","trakt",
        "ximalaya","qqmusic","tencent-video","producthunt","behance","dribbble","spotify","apple-podcasts"
    ]

    /// Additional facts for a partial card. Do not concatenate reviews, lyrics,
    /// related products or dynamic values obtained from other requests.
    func details(for site:String?) -> String? {
        guard let site, Self.scoped.contains(site) else { return nil }
        let types = data["@type"] as? [String] ?? [data.str("@type")]
        func field(_ value:String?) -> String? {
            guard let text = value?.blankNil, text.count <= 200, !text.contains("<"), !text.contains("://"),
                  text.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
            return text
        }
        func name(_ key:String) -> String? {
            let object = data[key] as? JSON ?? (data[key] as? [JSON])?.first
            return field(object?.str("name") ?? data.str(key))
        }
        var rows = [String]()
        func add(_ key:String, _ value:String?) {
            if let value { rows.append(key + " · " + value) }
        }
        switch site {
        case "ebay","etsy":
            guard types.contains("Product") else { return nil }
            add("品牌",name("brand"))
            add("型号",name("model"))
            if let offer = data["offers"] as? JSON,
               let amount = offer.str("price").wholeMatch(of:#/[0-9]{1,14}(?:\.[0-9]{1,6})?/#),
               let currency = offer.str("priceCurrency").wholeMatch(of:#/[A-Z]{3}/#) {
                add("页面标价（采集时）","\(amount.0) \(currency.0)")
            }
        case "tripadvisor","google-maps","yelp","alltrails":
            let places = ["Place","LocalBusiness","TouristAttraction","Restaurant","Hotel","LandmarksOrHistoricalBuildings"]
            guard types.contains(where:places.contains) else { return nil }
            if let address = data["address"] as? JSON {
                let parts = ["streetAddress","addressLocality","addressRegion","postalCode","addressCountry"]
                    .compactMap { field(address.str($0)) }
                add("地址",parts.joined(separator:", ").blankNil)
            } else { add("地址",field(data.str("address"))) }
        case "imdb","trakt","tencent-video":
            guard types.contains(where:["Movie","TVSeries","VideoObject"].contains) else { return nil }
            add("导演",name("director"))
            add("类型",field((data["genre"] as? [String])?.prefix(6).joined(separator:"、") ?? data.str("genre")))
            add("时长",field(data.str("duration")))
        case "qqmusic","ximalaya":
            guard types.contains(where:["MusicRecording","MusicAlbum","AudioObject","PodcastSeries","PodcastEpisode"].contains) else { return nil }
            add("艺人",name("byArtist"))
            add("专辑",name("inAlbum"))
            add("节目",name("partOfSeries"))
            add("时长",field(data.str("duration")))
        case "behance","dribbble","producthunt":
            guard types.contains(where:["VisualArtwork","CreativeWork","ImageObject","SoftwareApplication","Product"].contains) else { return nil }
            add("创作者",name("creator"))
            add("类别",name("applicationCategory") ?? name("artform"))
            add("系统",name("operatingSystem"))
        default: break
        }
        return rows.joined(separator:"\n\n").blankNil
    }

    var author:JSON { data["author"] as? JSON ?? (data["author"] as? [JSON])?.first ?? [:] }
    var text:String? { data.str("articleBody").blankNil ?? data.str("reviewBody").blankNil ?? data.str("text").blankNil }
    var images:[String] {
        (data["image"] as? [String]) ?? (data["image"] as? [JSON])?.map { $0.str("url") }
        ?? [(data["image"] as? JSON)?.str("url") ?? data.str("image")].filter { !$0.isEmpty }
    }
    func comments(source:String?) -> [Comment] {
        var all:[Comment] = []
        func read(_ raw:Any?,parent:String?,depth:Int) {
            guard depth < 12 else { return }
            let rows = raw as? [JSON] ?? (raw as? JSON).map { [$0] } ?? []
            for row in rows {
                guard all.count < 500, let id = row.str("@id").blankNil ?? row.str("identifier").blankNil ?? row.str("url").blankNil,
                      let body = row.str("text").blankNil else { continue }
                let name = (row["author"] as? JSON)?.str("name").blankNil ?? row.str("author").blankNil
                all.append(Comment(id:id,parent:parent,author:name,content:body,time:row.str("datePublished").blankNil,source:source))
                read(row["comment"],parent:id,depth:depth+1)
            }
        }
        read(data["comment"],parent:nil,depth:0)
        return all
    }
}
