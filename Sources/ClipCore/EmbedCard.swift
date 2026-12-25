import Foundation
import Intake

/// Opt in only for ordinary public work URLs. Never forward a query, hash,
/// unlisted video key, browser state, or the provider's embed HTML to a reader.
enum EmbedCard {
    static func request(for url:URL) -> URL? {
        guard url.web, url.scheme == "https", url.port == nil, url.fragment == nil, url.query == nil else { return nil }
        let endpoint:String
        if ["www.vimeo.com","vimeo.com"].contains(url.host), url.path.wholeMatch(of:#//[0-9]+/?/#) != nil {
            endpoint = "https://vimeo.com/api/oembed.json"
        } else if ["www.tiktok.com","tiktok.com"].contains(url.host),
                  url.path.wholeMatch(of:#//@[a-zA-Z0-9_.]+/video/[0-9]+/?/#) != nil {
            endpoint = "https://www.tiktok.com/oembed"
        } else { return nil }
        var parts = URLComponents(string:endpoint)
        let value = url.absoluteString.addingPercentEncoding(withAllowedCharacters:.alphanumerics.union(CharacterSet(charactersIn:"-._~")))
        guard let value else { return nil }
        parts?.percentEncodedQuery = "url=" + value
        return parts?.url
    }

    static func decode(_ data:Data,source:URL) -> Fetch? {
        let site = PageAdapter.forURL(source)
        guard request(for:source) != nil, let id = site.contentID(source),
              let row = try? JSONSerialization.jsonObject(with:data) as? JSON,
              row.str("type") == "video", row.str("provider_name").lowercased() == site.name.lowercased(),
              let title = row.str("title").blankNil else { return nil }
        let field = site.name == "TikTok" ? "embed_product_id" : "video_id"
        guard row.str(field) == id else { return nil }
        func tag(_ key:String,_ value:String) -> String {
            guard !value.isEmpty else { return "" }
            let text = value.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;")
                .replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;")
            return "<meta property=\"\(key)\" content=\"\(text)\">"
        }
        var head = tag("og:title",title) + tag("author",row.str("author_name"))
        head += tag("og:description",row.str("description").blankNil ?? title)
        if let photo = URL(string:row.str("thumbnail_url")), PublicWeb.allowed(photo) {
            head += tag("og:image",photo.absoluteString)
        }
        return Fetch(data:Data(("<html><head>"+head+"</head><body></body></html>").utf8),
                     finalURL:source,type:"application/json")
    }
}
