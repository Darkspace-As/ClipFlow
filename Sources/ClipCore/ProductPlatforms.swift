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
