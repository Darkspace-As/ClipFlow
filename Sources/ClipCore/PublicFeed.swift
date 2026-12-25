import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import SwiftSoup
import Intake

/// Only explicitly supported first-party public feeds. No feed discovery from untrusted HTML,
/// no forwarding query strings, and no fallback to the first item in a feed.
enum PublicFeed {
    static let limit = 2 << 20
    static let types = ["application/atom+xml","application/rss+xml","text/xml","application/xml"]

    static func request(for url:URL) -> URL? {
        guard PublicWeb.allowed(url), url.port == nil, url.query == nil, url.fragment == nil,
              !url.absoluteString.contains("%") else { return nil }
        switch url.host {
        case "www.ximalaya.com":
            guard url.path.wholeMatch(of:#//album/[1-9][0-9]{0,17}/#) != nil else { return nil }
            return url.appendingPathExtension("xml")
        case "medium.com":
            guard url.path.wholeMatch(of: #/\/@[A-Za-z0-9._-]+\/[A-Za-z0-9_-]+-[0-9a-f]{12}/#) != nil else { return nil }
            return URL(string:"https://medium.com/feed/" + url.pathComponents[1])
        case "www.producthunt.com":
            guard url.path.wholeMatch(of: #/\/products\/[a-z0-9-]+/#) != nil else { return nil }
            return URL(string:"https://www.producthunt.com/feed")
        default: return nil
        }
    }

    static func decode(_ data:Data, source:URL) -> Fetch? {
        guard request(for:source) != nil, data.count <= limit,
              let xml = String(data:data,encoding:.utf8), !xml.contains("\0"),
              !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY") else { return nil }
        let podcast = source.host == "www.ximalaya.com"
        let rss = source.host == "medium.com" || podcast
        let reader = FeedReader(rss:rss,podcast:podcast)
        let parser = XMLParser(data:data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse(), parser.parserError == nil else { return nil }
        if podcast {
            // Keep the series separate from its directory. Never assume an episode's
            // timestamp or enclosure belongs to the album itself.
            let channel = reader.fields
            guard reader.channel == source.absoluteString, channel["self"] == request(for:source)?.absoluteString,
                  let title = channel["title"]?.blankNil, title.count <= 300,
                  let content = channel["description"]?.blankNil, content.utf8.count <= 64 << 10,
                  let fragment = try? SwiftSoup.parseBodyFragment(content),
                  (try? fragment.select("script,style,iframe,object,video,audio,template,[hidden]").remove()) != nil,
                  let summary = try? fragment.text().blankNil, summary != title else { return nil }
            var head = EmbedCard.tag("og:title",title) + EmbedCard.tag("og:description",
                summary.replacingOccurrences(of:"![",with:"!&#91;"))
            if let author = channel["itunes:author"]?.blankNil, author.count <= 120 {
                head += EmbedCard.tag("author",author)
            }
            if let cover = channel["image"].flatMap(URL.init(string:)), PublicWeb.allowed(cover),
               cover.host?.hasSuffix(".xmcdn.com") == true, cover.query == nil,
               ["png","jpg","jpeg","webp"].contains(cover.pathExtension.lowercased()) {
                head += EmbedCard.tag("og:image",cover.absoluteString)
            }
            // Only collect a short index of linked public episodes. Never use
            // RSS enclosures, owner contact fields or third-party destinations.
            var seen = Set<String>(), links = [String]()
            for item in reader.items {
                guard let name = item["title"]?.blankNil, name.count <= 240,
                      let link = item["link"], link.wholeMatch(of:#/https://www\.ximalaya\.com/sound/[1-9][0-9]{0,17}/#) != nil,
                      seen.insert(link).inserted else { continue }
                links.append("<li><a href=\"\(link)\">\(EmbedCard.escaped(name))</a></li>")
                if links.count == 12 { break }
            }
            var body = ""
            if !links.isEmpty {
                body = "<section class=\"album-intro\"><p>" + EmbedCard.escaped(summary) +
                    "</p><h2>公开节目目录选摘</h2><ol>" + links.joined() + "</ol></section>"
            }
            return Fetch(data:Data(("<html><head>" + head + "</head><body>" + body + "</body></html>").utf8),
                         finalURL:source,type:"application/rss+xml")
        }
        let matches: [[String:String]]
        if rss {
            guard let owner = reader.channel.flatMap(URL.init(string:)), owner.host == "medium.com",
                  PublicWeb.allowed(owner), owner.path == "/" + source.pathComponents[1],
                  let id = PageAdapter.forURL(source).contentID(source) else { return nil }
            matches = reader.items.filter { row in
                guard row["guid"] == "https://medium.com/p/" + id,
                      let link = row["link"].flatMap(URL.init(string:)), PublicWeb.allowed(link),
                      link.host == "medium.com" else { return false }
                return PageAdapter.forURL(link).contentID(link) == id
            }
        } else {
            matches = reader.items.filter { $0["link"] == source.absoluteString &&
                $0["id"]?.wholeMatch(of: #/tag:www\.producthunt\.com,2005:Post\/[0-9]+/#) != nil }
        }
        guard matches.count == 1, let item = matches.first, let title = item["title"]?.blankNil,
              let content = item[rss ? "content:encoded" : "content"]?.blankNil,
              let doc = try? SwiftSoup.parseBodyFragment(content,source.absoluteString) else { return nil }
        var head = EmbedCard.tag("og:title",title)
        for (key,field) in [("author",rss ? "dc:creator" : "author/name"),
                            ("article:published_time",rss ? "pubDate" : "published"),
                            ("article:modified_time",rss ? "atom:updated" : "updated")] {
            if let value = item[field] { head += EmbedCard.tag(key,value) }
        }
        var body = ""
        do {
            try doc.select("script,style,form,iframe,object,video,audio,template,[hidden],img[width=1],img[height=1]").remove()
            if rss {
                guard let fragment = doc.body(), try !fragment.text().isEmpty,
                      let safe = try SwiftSoup.clean(fragment.html(),source.absoluteString,Whitelist.relaxed())?.blankNil else { return nil }
                head += EmbedCard.tag("clipflow:feed","medium")
                body = "<article>" + safe + "</article>"
            } else {
                // Subsequent paragraphs link to the discussion and external website.
                guard let first = try doc.select("body > p").first(), try first.select("a").isEmpty(),
                      let tagline = try first.text().blankNil else { return nil }
                head += EmbedCard.tag("og:description",tagline)
            }
        } catch { return nil }
        let page = "<html><head>" + head + "</head><body>" + body + "</body></html>"
        return Fetch(data:Data(page.utf8), finalURL:source, type:rss ? "application/rss+xml" : "application/atom+xml")
    }
}

private final class FeedReader: NSObject, XMLParserDelegate {
    private let container: [String]
    private var path = [String]()
    private var current = [String:String]()
    private var text = ""
    private(set) var channel: String?
    private(set) var items = [[String:String]]()

    private var sawChannel = false
    private let podcast:Bool
    private(set) var fields = [String:String]()

    init(rss:Bool,podcast:Bool) {
        container = rss ? ["rss","channel","item"] : ["feed","entry"]
        self.podcast = podcast
    }

    private func record(_ key:String,_ value:String?,_ parser:XMLParser) {
        guard let value, fields[key] == nil else { parser.abortParsing(); return }
        fields[key] = value
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attrs: [String:String]) {
        path.append(elementName)
        text = ""
        guard path.count <= 32, items.count <= 500 else { parser.abortParsing(); return }
        if podcast {
            if path == ["rss","channel"] {
                guard !sawChannel else { parser.abortParsing(); return }
                sawChannel = true
            }
            if path == ["rss","channel","atom:link"], attrs["rel"] == "self", attrs["type"] == "application/rss+xml" {
                record("self",attrs["href"],parser)
            } else if path == ["rss","channel","itunes:image"] {
                record("image",attrs["href"],parser)
            }
            if path == container { current = [:] }
            return
        }
        if path == container { current = [:] }
        if path == ["feed","entry","link"], attrs["rel"] == "alternate", attrs["type"] == "text/html" {
            guard current["link"] == nil, let link = attrs["href"] else { parser.abortParsing(); return }
            current["link"] = link
        }
        if path == ["feed","entry","content"], attrs["type"] != "html" { parser.abortParsing() }
    }

    func parser(_ parser:XMLParser,foundCharacters value:String) {
        if !podcast || path.count == 3 || podcastField { text += value }
    }
    func parser(_ parser:XMLParser,foundCDATA data:Data) {
        if !podcast || path.count == 3 || podcastField { text += String(decoding:data,as:UTF8.self) }
    }

    private var podcastField: Bool {
        path.count == 4 && path.starts(with:container) && (path.last == "link" || path.last == "title")
    }

    func parser(_ parser:XMLParser,didEndElement elementName:String,namespaceURI:String?,qualifiedName:String?) {
        defer { path.removeLast(); text = "" }
        let value = text.trimmingCharacters(in:.whitespacesAndNewlines)
        if path == ["rss","channel","link"] {
            guard channel == nil else { parser.abortParsing(); return }
            channel = value
        } else if podcast {
            if path == container {
                if items.count < 100 { items.append(current) }
            } else if podcastField {
                current[elementName] = current[elementName] == nil ? value : ""
            } else if path.count == 3, path.starts(with:["rss","channel"]),
               ["title","description","itunes:author"].contains(elementName) {
                record(elementName,value,parser)
            }
        } else if path == container {
            items.append(current)
        } else if path.starts(with:container) {
            let field = path.dropFirst(container.count).joined(separator:"/")
            let fields = container.first == "rss" ?
                ["title","guid","link","content:encoded","pubDate","atom:updated","dc:creator"] :
                ["title","id","author/name","published","updated","content"]
            if fields.contains(field) {
                guard current[field] == nil else { parser.abortParsing(); return }
                current[field] = value
            }
        }
    }
}
