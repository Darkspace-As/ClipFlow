import Foundation
import SwiftSoup

/// Interpret published schema.org descriptions as data. No page script is evaluated.
struct StructuredPost {
    var data:JSON = [:]
    init(_ document:Document) throws {
        let types = Set(["Article","NewsArticle","BlogPosting","SocialMediaPosting","DiscussionForumPosting","VideoObject","TechArticle",
                         "ReportageNewsArticle","Question","Answer","Review","Book","Movie","TVSeries",
                         "CreativeWork","Product","MusicAlbum","MusicRecording","MusicPlaylist","PodcastSeries",
                         "PodcastEpisode","AudioObject","VisualArtwork","VideoGame","ImageObject","SoftwareApplication",
                         "Restaurant","Hotel","Place","TouristAttraction","SportsEvent"])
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
                        data = post
                        return
                    }
                }
            }
        }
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
