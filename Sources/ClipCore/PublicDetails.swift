import Foundation
import SwiftSoup
import Intake

/// Small, page-bound sections on public listings. No script evaluation,
/// credentialed requests or traversal of reviews and neighboring places.
struct AttractionDetails {
    let name: String
    let lines: [String]
    let photos: [String]

    init?(_ doc: Document, url: URL, expected: String) throws {
        guard url.host == "www.tripadvisor.cn", PublicWeb.allowed(url),
              let key = expected.wholeMatch(of:#/Attraction_Review-g([0-9]+)-d([0-9]+)/#),
              try doc.select("head link[rel=canonical]").size() == 1,
              let raw = try doc.select("head link[rel=canonical]").first()?.field("href"),
              let canonical = URL(string:raw), canonical.host == url.host, PublicWeb.allowed(canonical),
              PageAdapter.forURL(url).contentID(canonical) == expected,
              try doc.select("script#__NEXT_DATA__").size() == 1,
              let node = try doc.select("script#__NEXT_DATA__[type=application/json]").first(),
              let data = try node.html().data(using:.utf8), data.count <= 2 << 20,
              let root = try? JSONSerialization.jsonObject(with:data) as? JSON,
              let props = root["props"] as? JSON, let page = props["pageProps"] as? JSON,
              let state = page["initialState"] as? JSON, let details = state["staticData"] as? JSON,
              let place = details["sightBasicInfo"] as? JSON, place.str("geoId") == String(key.1),
              place.str("ctripSightId") == String(key.2),
              ["","0",String(key.2)].contains(place.str("taLocationId")) else { return nil }

        func field(_ record:JSON, _ key:String, max:Int = 200) -> String? {
            guard let text = (record[key] as? String)?.blankNil, text.count <= max,
                  !text.contains("<"), !text.contains("://"),
                  text.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
            return text
        }
        let headings = try doc.select("[data-automation=mainH1] h1")
        guard headings.size() == 1, let name = field(place,"name"),
              try headings.first()?.text() == name, let address = field(place,"address",max:400),
              address != name, address.count >= 5 else { return nil }
        self.name = name
        var result = ["地址 · " + address]
        if let english = field(place,"enName"), english != name,
           try doc.select("[data-automation=mainH1]").text().contains(english) {
            result.append("外文名 · " + english)
        }
        let overview = try doc.select("[data-automation=WebPresentation_PoiOverviewWeb]").text()
        let tags = (details["tags"] as? [JSON] ?? []).prefix(8).compactMap { field($0,"displayName",max:60) }
            .filter { overview.contains($0) }
        if !tags.isEmpty { result.append("分类 · " + tags.joined(separator:"、")) }
        if let intro = field(place,"description",max:4000), overview.contains(intro) {
            result.append(intro)
        }
        lines = result.map(Clip.sharedLiteral)

        // Cross-check gallery URLs against actual img elements. Preserve the
        // gallery order, ignore the carousel's duplicate slides and never
        // rewrite a size suffix to request a purported original.
        let visible = Set(try doc.select("img[src][alt]").array().compactMap { image -> String? in
            guard image.field("alt")?.hasPrefix(name) == true else { return nil }
            return image.field("src")
        })
        var urls = [String]()
        for entry in (details["images"] as? [JSON] ?? []).prefix(40) {
            guard let large = entry["large"] as? JSON, let raw = large["url"] as? String,
                  visible.contains(raw), !urls.contains(raw), let image = URL(string:raw),
                  PublicWeb.allowed(image), image.port == nil, image.query == nil, image.fragment == nil,
                  image.host?.wholeMatch(of:#/dimg[0-9]{1,3}\.c-ctrip\.com/#) != nil,
                  image.path.wholeMatch(of:#//images/[a-zA-Z0-9_-]{1,160}\.(?:jpg|jpeg|png|webp)/#) != nil else { continue }
            urls.append(raw)
        }
        photos = urls
    }
}

extension PageAdapter {
    /// Only the published rules on an event page. Points, draw codes,
    /// private messages and template dialog text are deliberately excluded.
    static func eventRules(_ doc:Document, id:String) throws -> (String,String)? {
        let lists = try doc.select(".main .cntBox ul.know")
        guard lists.size() == 1, let list = lists.first() else { return nil }
        let entries = try list.select("li").array()
        guard (2...30).contains(entries.count) else { return nil }
        var rows = [String]()
        for (index, entry) in entries.enumerated() {
            let children = entry.children()
            guard children.isEmpty() || (children.size() == 1 && children.first()?.tagName() == "span" &&
                  children.first()?.children().isEmpty() == true && entry.ownText().contains("活动持续时间")),
                  let text = try entry.text().blankNil,
                  text.count <= 500, text.hasPrefix("\(index+1)."),
                  !text.contains("兑换码"), !text.contains("://") else { return nil }
            rows.append(Clip.sharedLiteral(text))
        }
        guard rows.contains(where:{ $0.contains("NGA玩家社区") }),
              rows.contains(where:{ $0.contains("活动持续时间") }) else { return nil }

        var name = try doc.title().blankNil
        // Some versions use a generic title. Only take the static title
        // literal alongside the same event's identifier.
        if name == "NGA" || name == nil {
            name = nil
            for script in try doc.select("script:not([src])") {
                let source = try script.html()
                guard source.utf8.count <= 128 << 10,
                      let key = source.firstMatch(of:#/var __API\s*=\s*'([a-zA-Z0-9_-]+)'/#),
                      id == "event/" + key.1,
                      let game = source.firstMatch(of:#/,__GAME_NAME\s*=\s*'([^'\\<>\r\n]{1,80})'/#) else { continue }
                guard name == nil else { return nil }
                name = String(game.1)
            }
        }
        guard let name, name.count <= 100 else { return nil }
        return (name + " · NGA 活动规则",rows.joined(separator:"\n\n"))
    }
}
