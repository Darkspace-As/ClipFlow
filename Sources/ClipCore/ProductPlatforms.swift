import Foundation
import SwiftSoup

// Keep the first 120 IDs stable for historical evidence and existing archives.
extension PlatformRegistry {
    static let additional: [PlatformDefinition] = [
        .init(121, "caixin", "财新", "caixin.com", "", "新闻", "^/[0-9-]+/([0-9]+)[.]html$", "#Main_Content_Val"),
        .init(122, "huxiu", "虎嗅", "huxiu.com", "", "文章", "^/article/([0-9]+)[.]html$", ".article-content-wrap, .article-content__body"),
        .init(123, "ithome", "IT之家", "ithome.com", "", "新闻", "^/0/([0-9]+/[0-9]+)[.]htm$", "#paragraph.post_content, #paragraph"),
        .init(124, "dongqiudi", "懂球帝", "dongqiudi.com", "", "新闻", "^/articles?/([0-9]+)(?:[.]html)?/?$", ".article-con, #article .con"),
        .init(125, "gamersky", "游民星空", "gamersky.com", "", "文章", "^/[^/]+/[0-9]+/([0-9]+(?:_[0-9]+)?)[.]shtml$", ".Mid2L_con"),
        .init(126, "ali213", "游侠网", "ali213.net", "", "新闻", "^/news/html/[0-9-]+/([0-9]+(?:_[0-9]+)?)[.]html$", "#Content.n_show"),
        .init(127, "xiachufang", "下厨房", "xiachufang.com", "", "食谱", "^/recipe/([0-9]+)/?$", ".recipe-show .steps"),
        .init(128, "cctv", "央视新闻", "news.cctv.com", "", "新闻", "^/[0-9]{4}/[0-9]{2}/[0-9]{2}/(ARTI[A-Za-z0-9]+)[.]shtml$", "#content_area.content_area"),
        .init(129, "bandcamp", "Bandcamp", "bandcamp.com", "", "音乐", "^/((?:album|track|certified|features|lists)/[a-zA-Z0-9_-]+)/?$", "#trackInfoInner .tralbum-about, .daily-article-body"),
    ]
}

extension PageAdapter {
    /// Album URLs must be present in the page and match the caption sequence
    /// of the visible tab. No requests for other tabs or hidden merchant data.
    func merchantPhotos(_ doc:Document) throws -> [(String,String)] {
        let captions = try doc.select(".pic-cont .img-item .img-desc").array().map { try $0.text() }
        guard (1...80).contains(captions.count), Set(captions).count > 1 else { return [] }
        let token = "window._appState = "
        for tag in try doc.select("script:not([src])") {
            let raw = tag.data().trimmingCharacters(in:.whitespacesAndNewlines)
            guard raw.hasPrefix(token), raw.hasSuffix(";"), raw.utf8.count <= 2 << 20,
                  let state = try? JSONSerialization.jsonObject(with:Data(raw.dropFirst(token.count).dropLast().utf8)) as? JSON,
                  state.str("title") == "商家相册", let tabs = state["albumList"] as? [JSON] else { continue }
            let matches = tabs.compactMap { $0["imgs"] as? [JSON] }.filter { items in
                items.map { $0.str("imgDesc") } == captions
            }
            guard matches.count == 1, let photos = matches.first else { return [] }
            return photos.compactMap { item in
                guard let raw = (item["urls"] as? [String])?.first, let image = URL(string:raw),
                      PublicWeb.allowed(image), image.host == "img.meituan.net", image.query == nil,
                      ["jpg","jpeg","png","webp"].contains(image.pathExtension.lowercased()) else { return nil }
                return (raw,item.str("imgDesc"))
            }
        }
        return []
    }

    // Match the public display image to the artwork's structured identity.
    // Do not substitute a social card, a neighbour, or an original-file URL.
    func displayArtwork(_ doc:Document,id:String) throws -> String? {
        let images = try doc.select("img[property=contentUrl][fetchpriority=high]")
        guard images.size() == 1, let raw = images.first()?.field("src"),
              let image = URL(string:raw), PublicWeb.allowed(image), image.host?.hasSuffix(".wixmp.com") == true else { return nil }
        for script in try doc.select("script[type=application/ld+json]") {
            guard let graph = try? JSONSerialization.jsonObject(with:Data(script.data().utf8)) as? JSON,
                  let rows = graph["@graph"] as? [JSON] else { continue }
            for row in rows where row.str("@type") == "WebPage" {
                guard let art = row["mainEntity"] as? JSON,
                      let url = URL(string:art.str("url")), contentID(url) == id,
                      art["isAccessibleForFree"] as? Bool == true, art.str("contentRating") == "Safe",
                      let data = art["image"] as? JSON, data.str("contentUrl") == raw else { continue }
                return raw
            }
        }
        return nil
    }

    func merchantDetails(_ doc:Document, clip:inout Clip) throws {
        let headers = try doc.select(".shop-head .shopName")
        guard headers.size() == 1, let name = try headers.first()?.text().blankNil,
              try clip.title.contains(name) || doc.title().contains(name) else { return }
        let dishes = try doc.select(".shop-dish-pc .dishName").array().prefix(30)
            .compactMap { try $0.text().blankNil }.map(Clip.sharedLiteral)
        guard !dishes.isEmpty else { return }
        var lines = [String]()
        for (field,selector) in [("区域",".region"),("类别",".category"),("人均",".price"),("评分",".star-score")] {
            let nodes = try doc.select(".shop-head " + selector)
            if nodes.size() == 1, let value = try nodes.first()?.text().blankNil, value.count <= 60 {
                lines.append(field + " · " + Clip.sharedLiteral(value))
            }
        }
        guard lines.count >= 2 else { return }
        clip.title = name
        clip.markdown = lines.joined(separator:"\n\n") + "\n\n## 页面推荐菜\n\n- " + dishes.joined(separator:"\n- ")
        clip.contentRule = "work:merchant"
        clip.bodyResult = .partial
        clip.warnings.append("仅保存可见商户信息和菜品，未获取完整地址和用户点评。")
    }
}
