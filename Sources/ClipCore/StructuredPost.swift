import Foundation
import SwiftSoup
import Intake

/// Interpret published schema.org descriptions as data. No page script is evaluated.
struct StructuredPost {
    var data:JSON = [:]
    init(_ document:Document, source:URL? = nil) throws {
        let types = Set(["Article","NewsArticle","BlogPosting","SocialMediaPosting","DiscussionForumPosting","VideoObject","TechArticle",
                         "ReportageNewsArticle","Question","Answer","Review","Book","Movie","TVSeries",
                         "CreativeWork","Product","MusicAlbum","MusicRecording","MusicPlaylist","PodcastSeries",
                         "PodcastEpisode","AudioObject","VisualArtwork","VideoGame","ImageObject","SoftwareApplication",
                         "Restaurant","Hotel","Place","TouristAttraction","TouristTrip","SoftwareSourceCode","SportsEvent","LocalBusiness","LandmarksOrHistoricalBuildings"])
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
                        // New types describe the work. Never use executable examples
                        // or an itinerary as article text on unrelated pages.
                        if type == "SoftwareSourceCode" && PlatformRegistry.match(source)?.id != "codepen" { continue }
                        if type == "TouristTrip" && PlatformRegistry.match(source)?.id != "alltrails" { continue }
                        if type == "Review", let site = PlatformRegistry.match(source),
                           ["ebay","etsy","yelp","imdb","tripadvisor","trakt","alltrails"].contains(site.id) { continue }
                        if let source, let site = PlatformRegistry.match(source),
                           Self.scoped.contains(site.id) {
                            let adapter = PageAdapter.forURL(source)
                            let expected = adapter.contentID(source)
                            if site.id == "chiphell" && expected == nil { continue }
                            var declared = [post.str("url").blankNil].compactMap { $0 }
                            if let identity = post.str("@id").blankNil, identity.hasPrefix("https://"),
                               let link = URL(string:identity), adapter.contentID(link) != nil {
                                declared.append(identity)
                            }
                            guard declared.allSatisfy({ raw in
                                guard let target = URL(string:raw,relativeTo:source)?.absoluteURL, target.web,
                                      PlatformRegistry.match(target)?.id == site.id else { return false }
                                if let expected { return adapter.contentID(target) == expected }
                                return source.path == target.path
                            }) else { continue }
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
        "ximalaya","qqmusic","tencent-video","producthunt","behance","dribbble","spotify","apple-podcasts",
        "chiphell","kuaishou","xueqiu","codepen"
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
        case "codepen":
            guard types.contains("SoftwareSourceCode") else { return nil }
            add("编程语言",name("programmingLanguage"))
            add("运行环境",name("runtimePlatform"))
        case "kuaishou":
            guard types.contains("VideoObject") else { return nil }
            add("时长",field(data.str("duration")))
        case "alltrails" where types.contains("TouristTrip"):
            add("适用人群",name("touristType"))
            if let destination = data["itinerary"] as? JSON, destination.str("@type") == "Place" {
                add("路线地点",field(destination.str("name")))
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
    var text:String? {
        let names = data["@type"] as? [String] ?? [data.str("@type")]
        if names.contains(where:["SoftwareSourceCode","MusicAlbum","MusicRecording","MusicPlaylist","TouristTrip"].contains) { return nil }
        return data.str("articleBody").blankNil ?? data.str("reviewBody").blankNil ?? data.str("text").blankNil
    }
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
