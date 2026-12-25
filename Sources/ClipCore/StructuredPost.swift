import Foundation
import SwiftSoup
import Intake

/// Interpret published schema.org descriptions as data. No page script is evaluated.
struct StructuredPost {
    var data:JSON = [:]
    private var hasWorkAddress = false
    private(set) var boundPostRule:String?
    init(_ document:Document, source:URL? = nil) throws {
        let types = Set(["Article","NewsArticle","BlogPosting","SocialMediaPosting","DiscussionForumPosting","VideoObject","TechArticle",
                         "ReportageNewsArticle","Question","Answer","Review","Book","Movie","TVSeries","TVEpisode","TVSeason",
                         "CafeOrCoffeeShop","Bakery","Store",
                         "CreativeWork","Product","MusicAlbum","MusicRecording","MusicPlaylist","PodcastSeries",
                         "PodcastEpisode","AudioObject","VisualArtwork","VideoGame","ImageObject","SoftwareApplication",
                         "Restaurant","Hotel","Place","TouristAttraction","TouristTrip","SoftwareSourceCode","SportsEvent","LocalBusiness","LandmarksOrHistoricalBuildings"])
        for node in try document.select("script[type='application/ld+json']") {
            let raw = try node.html()
            guard raw.utf8.count < 1 << 20, let object = try? JSONSerialization.jsonObject(with:Data(raw.utf8)) else { continue }
            let rows = object as? [JSON] ?? (object as? JSON).map { [$0] } ?? []
            for row in rows {
                let graph: [JSON]
                if let source, let site = PlatformRegistry.match(source),
                   Self.workTypes[site.id] != nil, let target = Self.mainPage(row,source:source) {
                    // Do not fall through to publisher or recommended nodes if
                    // the explicitly linked work is missing or ambiguous.
                    graph = [target]
                } else {
                    graph = [row] + (row["@graph"] as? [JSON] ?? [])
                }
                for candidate in graph {
                    let post = candidate["mainEntity"] as? JSON ?? candidate
                    let names = post["@type"] as? [String] ?? [post.str("@type")]
                    if let type = names.first(where:types.contains) {
                        // A graph commonly puts the publisher's logo before its article.
                        if type == "ImageObject" && graph.count > 1 { continue }
                        if ["TVEpisode","TVSeason"].contains(type), PlatformRegistry.match(source)?.id != "trakt" { continue }
                        if ["CafeOrCoffeeShop","Bakery","Store"].contains(type), PlatformRegistry.match(source)?.id != "yelp" { continue }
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
                            if let allowed = Self.workTypes[site.id] {
                                guard names.contains(where:allowed.contains) else { continue }
                                if site.id == "zhidao" {
                                    guard let expected, expected.contains("/answer/") ? type == "Answer" : type == "Question" else { continue }
                                }
                                if site.id == "ebay", let expected, !expected.hasPrefix("topic/"), type != "Product" { continue }
                            }
                            var declared = [post.str("url").blankNil].compactMap { $0 }
                            if Self.workTypes[site.id] != nil {
                                declared = Self.addresses(post)
                                if candidate["mainEntity"] is JSON { declared += Self.addresses(candidate) }
                            }
                            if let identity = post.str("@id").blankNil, identity.hasPrefix("https://"),
                               let link = URL(string:identity), adapter.contentID(link) != nil {
                                declared.append(identity)
                            }
                            guard declared.allSatisfy({ raw in
                                guard let target = URL(string:raw,relativeTo:source)?.absoluteURL, target.web,
                                      PlatformRegistry.match(target)?.id == site.id else { return false }
                                if site.id == "codepen", let owner = PageAdapter.penOwner(source),
                                   PageAdapter.penOwner(target)?.lowercased() != owner.lowercased() { return false }
                                if let expected { return adapter.contentID(target) == expected }
                                return source.path == target.path
                            }) else { continue }
                            if Self.workTypes[site.id] != nil,
                               [candidate,post].contains(where:{ ["false","0"].contains($0.str("isAccessibleForFree").lowercased()) }) {
                                data = ["isAccessibleForFree":false]
                                return
                            }
                            hasWorkAddress = !declared.isEmpty && expected != nil
                        }
                        if let source, let site = PlatformRegistry.match(source),
                           ["taptap","bluesky","linkedin"].contains(site.id),
                           ["DiscussionForumPosting","SocialMediaPosting"].contains(type) {
                            let raw = post.str("url").blankNil ?? post.str("@id").blankNil
                            if let raw {
                                guard let page = URL(string:raw,relativeTo:source)?.absoluteURL,
                                      PlatformRegistry.match(page)?.id == site.id,
                                      page.host == source.host, page.path == source.path else { continue }
                                if site.id == "bluesky" {
                                    let uri = post.str("identifier")
                                    guard uri.hasPrefix("at://did:"), uri.hasSuffix("/app.bsky.feed.post/" + source.lastPathComponent) else { continue }
                                }
                                boundPostRule = "work:" + site.id
                            }
                        }
                        data = post
                        return
                    }
                }
            }
        }
    }
    /// Resolve one local WebPage -> work edge and a small set of byline and
    /// answer references. No JSON-LD contexts, network loads or recursion.
    private static func mainPage(_ row: JSON, source: URL) -> JSON? {
        guard let graph = row["@graph"] as? [JSON] else { return nil }
        let adapter = PageAdapter.forURL(source)
        guard let expected = adapter.contentID(source) else { return nil }
        let pages = ([row] + graph).filter { item in
            let types = item["@type"] as? [String] ?? [item.str("@type")]
            return types.contains(where:["QAPage","WebPage","ItemPage"].contains) && item["mainEntity"] != nil
        }
        guard !pages.isEmpty else { return nil }
        guard pages.count == 1, graph.count <= 512, var page = pages.first else { return [:] }
        var declared = addresses(page)
        if let ref = page.str("@id").blankNil, !ref.hasPrefix("#") { declared.append(ref) }
        guard !declared.isEmpty, declared.allSatisfy({ raw in
            guard let link = URL(string:raw,relativeTo:source)?.absoluteURL, link.web,
                  link.host == source.host, link.port == source.port else { return false }
            return adapter.contentID(link) == expected
        }) else { return [:] }

        func resolve(_ input: Any?) -> JSON? {
            guard let input else { return nil }
            if let inline = input as? JSON, inline["@type"] != nil { return inline }
            guard let ref = (input as? String) ?? ((input as? JSON)?["@id"] as? String),
                  (input as? JSON)?.count ?? 1 == 1,
                  let link = URL(string:ref,relativeTo:source)?.absoluteURL,
                  link.web, link.host == source.host, link.port == source.port,
                  link.fragment?.blankNil != nil, adapter.contentID(link) == expected else { return nil }
            let rows = graph.filter { $0.str("@id") == ref }
            return rows.count == 1 ? rows.first : nil
        }
        guard var work = resolve(page["mainEntity"]), work["@type"] != nil else { return [:] }
        // Only a fragment reference can be replaced. Leave plain author names
        // and existing embedded records intact.
        func byline(_ record: inout JSON) {
            guard let ref = record["author"] as? JSON, ref.count == 1,
                  let author = resolve(ref), ["Person","Organization"].contains(author.str("@type")),
                  !["false","0"].contains(author.str("isAccessibleForFree").lowercased()) else { return }
            record["author"] = author
        }
        byline(&work)
        if work.str("@type") == "Question", let ref = work["acceptedAnswer"] as? JSON,
           var answer = resolve(ref), answer.str("@type") == "Answer" {
            byline(&answer)
            work["acceptedAnswer"] = answer
        }
        page["url"] = declared[0]
        page["mainEntity"] = work
        return page
    }

    /// A detail page can carry a publishing organization, reviews and
    /// recommended works ahead of the entity that actually owns the URL.
    private static let workTypes:[String:Set<String>] = [
        "heybox":["DiscussionForumPosting","SocialMediaPosting","Article","BlogPosting"],
        "zhidao":["Question","Answer"], "codepen":["SoftwareSourceCode","CreativeWork"],
        "dribbble":["VisualArtwork","CreativeWork","ImageObject","VideoObject"],
        "trakt":["Movie","TVSeries","TVEpisode","TVSeason","VideoObject"],
        "yelp":["LocalBusiness","Place","Hotel","Restaurant","CafeOrCoffeeShop","Bakery","Store"],
        "ebay":["Product","DiscussionForumPosting","Article","SocialMediaPosting","BlogPosting"]
    ]

    /// Reject conflicting page bindings even if the pen hash or numeric ID
    /// happens to agree. Never copy code, iframe HTML or another question's answer.
    private static func addresses(_ record:JSON) -> [String] {
        let main = record["mainEntityOfPage"] as? JSON
        return [record.str("url"),record.str("mainEntityOfPage"),main?.str("@id"),main?.str("url")]
            .compactMap { $0?.blankNil }
    }

    func acceptedAnswer(for source:URL) -> String? {
        guard source.host == "zhidao.baidu.com",
              let question = source.path.wholeMatch(of:#//question/([1-9][0-9]{0,23})\.html/#),
              data.str("@type") == "Question",
              hasWorkAddress,
              let answer = data["acceptedAnswer"] as? JSON, answer.str("@type") == "Answer",
              !["false","0"].contains(answer.str("isAccessibleForFree").lowercased()),
              let text = answer.str("text").blankNil, text.count <= 200_000,
              !text.contains("<"), !text.contains("请登录") else { return nil }
        var identities = Self.addresses(answer)
        if let id = answer.str("@id").blankNil, !id.hasPrefix("#") { identities.append(id) }
        for ref in identities {
            guard let link = URL(string:ref,relativeTo:source)?.absoluteURL, link.web,
                  link.host == source.host, link.port == nil else { return nil }
            if link.path == source.path { continue }
            guard let path = link.path.wholeMatch(of:#//question/([0-9]+)/answer/[0-9]+(?:\.html)?/#),
                  path.1 == question.1 else { return nil }
        }
        let owner = (answer["author"] as? JSON)?.str("name").blankNil
        let byline = owner.flatMap { $0.count <= 80 && !$0.contains("\n") ? " · " + Clip.sharedLiteral($0) : nil } ?? ""
        return "采纳回答" + byline + "\n\n" + Clip.sharedLiteral(text)
    }

    private static let scoped:Set<String> = [
        "ebay","etsy","tripadvisor","google-maps","yelp","alltrails","imdb","trakt",
        "ximalaya","qqmusic","tencent-video","producthunt","behance","dribbble","spotify","apple-podcasts",
        "chiphell","kuaishou","xueqiu","codepen","heybox","zhidao"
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
            let places = ["Place","LocalBusiness","TouristAttraction","Restaurant","Hotel","LandmarksOrHistoricalBuildings","CafeOrCoffeeShop","Bakery","Store"]
            guard types.contains(where:places.contains) else { return nil }
            if let address = data["address"] as? JSON {
                let parts = ["streetAddress","addressLocality","addressRegion","postalCode","addressCountry"]
                    .compactMap { field(address.str($0)) }
                add("地址",parts.joined(separator:", ").blankNil)
            } else { add("地址",field(data.str("address"))) }
        case "imdb","trakt","tencent-video":
            guard types.contains(where:["Movie","TVSeries","TVEpisode","TVSeason","VideoObject"].contains) else { return nil }
            if types.contains("TVEpisode") || types.contains("TVSeason") {
                add("剧集",name("partOfSeries"))
                add("季",name("partOfSeason"))
                add("集号",field(data.str("episodeNumber")))
            }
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
