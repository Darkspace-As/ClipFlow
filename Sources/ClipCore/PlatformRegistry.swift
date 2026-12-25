import Foundation
import Intake

/// The number belongs to the breadth plan. The string ID is stable across display-name changes.
/// Domain entries may include an exact path prefix on a multi-product host.
public struct PlatformDefinition {
    public let number: Int
    public let id, name, kind: String
    public let domains, shortcuts: [String]
    let pathPattern, selectors: String

    init(_ number:Int, _ id:String, _ name:String, _ domains:String, _ shortcuts:String,
         _ kind:String, _ pathPattern:String, _ selectors:String) {
        self.number = number
        self.id = id
        self.name = name
        self.domains = domains.split(separator:" ").map(String.init)
        self.shortcuts = shortcuts.split(separator:" ").map(String.init)
        self.kind = kind
        self.pathPattern = pathPattern
        self.selectors = selectors
    }

    public var shareOnly: Bool { ["moments","channels","qzone","discord"].contains(id) }
    func acceptsNetwork(_ url:URL) -> Bool {
        if id == "kuaishou", PlatformRegistry.isKuaishouShare(url) {
            guard url.path.wholeMatch(of:#//fw/(?:photo|long-video)/[a-zA-Z0-9_-]{8,48}/?/#) != nil else { return false }
            let ids = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.filter { $0.name == "photoId" } ?? []
            return ids.isEmpty || (ids.count == 1 && ids.first?.value == url.lastPathComponent)
        }
        if id == "snapchat" { return url.path.wholeMatch(of:#//(?:@[A-Za-z0-9_.-]+/)?spotlight/[A-Za-z0-9_-]+/?/#) != nil }
        guard !shareOnly else { return false }
        if id == "telegram" {
            // Public channel permalinks only. Never resolve invite codes or private /c/ links.
            return url.path.wholeMatch(of:#//(?:s/)?[a-zA-Z][a-zA-Z0-9_]{3,}/[0-9]+/?/#) != nil
        }
        return true
    }
    func category(_ url:URL?) -> String {
        if let url, let article = Publication(url) { return article.kind }
        let path = url?.path ?? ""
        switch id {
        case "kuaishou" where url?.host == "ir.kuaishou.com" || path.hasPrefix("/help/feedback/"),
             "chiphell" where path.hasPrefix("/article-"),
             "guancha" where url?.host == "user.guancha.cn" && (path == "/main/content" || path.hasPrefix("/main/content/id/")),
             "alltrails" where path.hasPrefix("/blog/"): return "文章"
        case "xueqiu" where url?.host == "stockn.xueqiu.com" && path.hasSuffix(".pdf"): return "文档"
        case "weibo" where path == "/ttarticle/p/show": return "文章"
        case "nga" where url?.host == "nga.178.com" && path.hasPrefix("/misc/event/"): return "活动"
        case "heybox" where url?.host == "api.xiaoheihe.cn" && path == "/game/get_game_detail_share": return "游戏"
        case "ebay" where url?.host == "community.ebay.com" && path.contains("/topic/"),
             "trakt" where url?.host == "forums.trakt.tv" && path.hasPrefix("/t/"): return "讨论"
        case "bilibili" where path.hasPrefix("/read/"), "acfun" where path.hasPrefix("/a/"): return "文章"
        case "bilibili" where path.hasPrefix("/opus/") || url?.host == "t.bilibili.com",
             "douyin" where path.contains("/note/"), "tiktok" where path.contains("/photo/"): return "图文"
        case "instagram" where path.contains("/reel"), "rednote" where path.contains("/video/"),
             "facebook" where path.contains("/videos/") || path.contains("/reel/"),
             "gcores" where path.hasPrefix("/videos/"): return "视频"
        case "spotify" where path.contains("/episode/") || path.contains("/show/"),
             "gcores" where path.hasPrefix("/radios/"): return "播客"
        case "douban" where path.contains("/review/"), "smzdm" where url?.host == "post.smzdm.com",
             "zhihu" where url?.host == "zhuanlan.zhihu.com": return "文章"
        case "toutiao" where url?.host == "baike.toutiao.com" && path.hasPrefix("/detail/"): return "文章"
        case "douban" where path.contains("/group/"): return "讨论"
        case "douban" where url?.host == "book.douban.com": return "图书"
        default: return kind
        }
    }
}

public enum PlatformRegistry {
    // number, ID, display name, domains, short hosts, default kind, scoped identity, body selectors in priority order
    public static let all: [PlatformDefinition] = [
        .init(1, "rednote", "小红书", "xiaohongshu.com", "xhslink.com", "图文", "/(?:explore|discovery/item)/([a-zA-Z0-9]+)(?:/|$)", "#detail-desc, .author-desc-content, .note-content .desc, .note-desc, .note-content"),
        .init(2, "douyin", "抖音", "douyin.com iesdouyin.com", "v.douyin.com", "视频", "^/(?:share/)?(?:video|note)/([0-9]+)(?:/|$)", "[data-e2e=video-desc], .message-con__content, .video-info .desc"),
        .init(3, "kuaishou", "快手", "kuaishou.com gifshow.com v.m.chenzhongtech.com/fw/photo v.m.chenzhongtech.com/fw/long-video kphm5nf3.m.chenzhongtech.com/fw/photo", "v.kuaishou.com", "视频", "^/(?:short-video|photo)/([A-Za-z0-9_-]+)(?=/|$)", ".video-info-title, .photo-desc, .video-detail .caption, .video-detail .video-desc, .js-question-detail .detail"),
        .init(4, "bilibili", "哔哩哔哩", "bilibili.com", "b23.tv bili2233.cn", "视频", "^/((?:video/(?:BV[A-Za-z0-9]+|av[0-9]+)|read/cv[0-9]+|bangumi/play/ep[0-9]+))(?=/|$)", "#v_desc .desc-info-text, #v_desc, .article-holder, .opus-module-content"),
        .init(5, "weibo", "微博", "weibo.com weibo.cn", "", "帖子", "^/(?:detail|status|[0-9]+)/([a-zA-Z0-9]+)(?=/|$)", ".wbpro-feed-ogText, .weibo-text, .WB_text, .detail_wbtext"),
        .init(6, "zhihu", "知乎", "zhihu.com", "", "问答", "^/(?:en/)?(question/[0-9]+(?:/answer/[0-9]+)?|p/[0-9]+|answer/[0-9]+)(?=/|$)", ".Post-RichText, .AnswerItem .RichText, .QuestionRichText"),
        .init(7, "tieba", "百度贴吧", "tieba.baidu.com tieba.com", "", "讨论", "^/p/([0-9]+)(?=/|$)", ".d_post_content_firstfloor .d_post_content, .d_post_content, .thread-content"),
        .init(8, "douban", "豆瓣", "douban.com", "", "书影音", "^/((?:(?:book|movie|music)/)?(?:subject|review|note|group/topic|doulist)/[0-9]+)(?=/|$)", "#link-report .intro, .review-content, .topic-content, .note, #link-report"),
        .init(9, "coolapk", "酷安", "coolapk.com coolapk.cn", "", "图文", "^/feed/([0-9]+)(?:/|$)", ".feed-article-message, .feed-message, .feed-article-content, .feed-content, .feed-detail"),
        .init(10, "heybox", "小黑盒", "xiaoheihe.cn heybox.cn", "", "图文", "/(?:link|bbs|share/detail)/([a-fA-F0-9]+)(?:/|$)", ".image-text__container .image-text__content, .image-text__content, .post__content .hb-article, .bbs-link-article-content .hb-article, .bbs-link-article-content, .hb-article, .article-content, .post-content, #post-static article, .post-body"),
        .init(11, "wechat", "微信公众号", "mp.weixin.qq.com", "", "文章", "^/s/([A-Za-z0-9_-]+)(?=/|$)", "#js_content, .rich_media_content"),
        .init(12, "channels", "微信视频号", "channels.weixin.qq.com finder.video.qq.com", "", "视频", "", ".finder-desc"),
        .init(13, "moments", "微信朋友圈", "", "", "帖子", "", ""),
        .init(14, "qzone", "QQ空间", "qzone.qq.com", "", "帖子", "^/([0-9]+/(?:mood|blog)/[A-Za-z0-9_-]+)(?=/|$)", ".f-info, .blog-content"),
        .init(15, "toutiao", "今日头条", "toutiao.com toutiao.cn", "", "新闻", "^/(?:article|i|group)/?([0-9]+)(?=/|$)", ".article-content, .tt-article-content, .xgbk-markdown-body"),
        .init(16, "ixigua", "西瓜视频", "ixigua.com", "v.ixigua.com", "视频", "^/(?:video/)?([0-9]+)(?=/|$)", ".videoDesc, .video-info-desc"),
        .init(17, "tencent-video", "腾讯视频", "v.qq.com film.qq.com", "", "视频", "/([A-Za-z0-9]+)\\.html$", ".video_desc, .video_summary"),
        .init(18, "iqiyi", "爱奇艺", "iqiyi.com", "iqiyi.cn", "视频", "^/([va]_[a-zA-Z0-9]+)\\.html$", ".episodeIntro-brief, .album-intro, .video-desc"),
        .init(19, "youku", "优酷", "youku.com", "", "视频", "/id_([A-Za-z0-9=]+)\\.html$", ".videoInfo-desc, .summary"),
        .init(20, "mgtv", "芒果TV", "mgtv.com hunantv.com", "", "视频", "^/b/([0-9]+/[0-9]+)\\.html$", ".video-intro, .v-panel-info"),
        .init(21, "sohu-video", "搜狐视频", "tv.sohu.com my.tv.sohu.com", "", "视频", "^/v/([A-Za-z0-9=_-]+)\\.html$", ".video-intro, .intro-info"),
        .init(22, "acfun", "AcFun", "acfun.cn", "", "视频", "^/v/(ac[0-9]+)(?=/|$)", ".video-description, .article-content"),
        .init(23, "hupu", "虎扑", "hupu.com", "", "讨论", "^/([0-9]+)\\.html$", "div[class*=main-post-info] .main-thread .thread-content-detail, .main-thread .thread-content-detail, .post-message, .thread-content"),
        .init(24, "nga", "NGA玩家社区", "nga.cn nga.178.com ngabbs.com", "", "讨论", "", "#postcontent0, .postcontent"),
        .init(25, "taptap", "TapTap", "taptap.cn taptap.com", "", "游戏", "^/(app/[0-9]+|moment/[0-9]+|topic/[0-9]+)(?=/|$)", ".app-description, .moment-content, .topic-content"),
        .init(26, "3839", "好游快爆", "3839.com 3839app.com", "", "游戏", "^/(wenda/[0-9]+/[0-9]+)\\.htm$", ".artCon > .content, .game-intro, .game_detail, .game-desc"),
        .init(27, "miyoushe", "米游社", "miyoushe.com mys.mihoyo.com", "", "帖子", "^/([a-z]+/article/[0-9]+)(?=/|$)", ".mhy-article-page__content .mhy-img-text-article__content, .mhy-article-page__content, .mhy-article__content"),
        .init(28, "gcores", "机核", "gcores.com", "", "文章", "^/((?:articles|radios|videos)/[0-9]+)(?=/|$)", ".articlePage_content .story-show .public-DraftEditor-content, .original-content, .article-content, .richText"),
        .init(29, "jike", "即刻", "okjike.com", "", "帖子", "^/(?:originalPosts|originalPost)/([a-f0-9]+)(?=/|$)", ".post-content, .post-text, .text > .wrap"),
        .init(30, "lofter", "LOFTER", "lofter.com", "", "图文", "^/post/([A-Za-z0-9_]+)(?=/|$)", ".post-ctc, .post-content"),
        .init(31, "jianshu", "简书", "jianshu.com", "", "文章", "^/p/([a-f0-9]+)(?=/|$)", "div[role=main] section > article, .show-content, .article-content"),
        .init(32, "sspai", "少数派", "sspai.com", "", "文章", "^/post/([0-9]+)(?=/|$)", ".article-body, .article-content"),
        .init(33, "v2ex", "V2EX", "v2ex.com", "", "讨论", "^/t/([0-9]+)(?=/|$)", ".topic_content"),
        .init(34, "csdn", "CSDN", "csdn.net", "", "文章", "/article/details/([0-9]+)(?=/|$)", "#content_views, #article_content"),
        .init(35, "juejin", "掘金", "juejin.cn juejin.im", "", "文章", "^/post/([a-zA-Z0-9]+)(?=/|$)", "#article-root, .article-content"),
        .init(36, "oschina", "开源中国", "oschina.net", "osc.cn", "文章", "/(blog/[0-9]+|news/[0-9]+)(?=/|$)", ".article-detail, #articleContent, .blog-content, .plan-text"),
        .init(37, "cnblogs", "博客园", "cnblogs.com", "", "文章", "^/([^/]+/p/[^/]+)\\.html$", "#cnblogs_post_body"),
        .init(38, "52pojie", "吾爱破解", "52pojie.cn", "", "讨论", "^/thread-([0-9]+)-1-1\\.html$", ".t_f"),
        .init(39, "chiphell", "Chiphell", "chiphell.com", "", "讨论", "^/thread-([0-9]+)-1-1\\.html$", ".t_f"),
        .init(40, "smzdm", "什么值得买", "smzdm.com", "", "商品", "^/p/([a-z0-9]+)(?=/|$)", ".detail-article article.J_article, .articleContent, .article-content, .item-box, .J_basic"),
        .init(41, "xueqiu", "雪球", "xueqiu.com", "", "帖子", "^/([0-9]+/[0-9]+)(?=/|$)", ".article__bd__detail, .status-content"),
        .init(42, "eastmoney", "东方财富", "eastmoney.com", "", "新闻", "^/a/([0-9]+)\\.html$", "#ContentBody, #post_content"),
        .init(43, "36kr", "36氪", "36kr.com", "", "新闻", "^/(?:zh/)?p/([0-9]+)(?=/|$)", ".articleDetailContent, .common-width, .article-content"),
        .init(44, "thepaper", "澎湃新闻", "thepaper.cn", "", "新闻", "^/newsDetail_forward_([0-9]+)(?=/|$)", "div[class^=cententWrapBox__] > div[class^=cententWrap__], .news_txt, .newscontent, [class*=index_cententWrap]"),
        .init(45, "netease-news", "网易新闻", "www.163.com news.163.com m.163.com 3g.163.com sports.163.com money.163.com ent.163.com tech.163.com", "", "新闻", "/article/([A-Z0-9]+)\\.html(?=/|$)", ".post_body, #endText"),
        .init(46, "tencent-news", "腾讯新闻", "news.qq.com new.qq.com view.inews.qq.com", "", "新闻", "^/(?:rain/a|a|k)/([A-Za-z0-9]+)(?=/|$)", ".rich_media_content, .content-article, .article-content"),
        .init(47, "sohu-news", "搜狐新闻", "sohu.com", "", "新闻", "^/a/([0-9]+_[0-9]+)(?=/|$)", "#mp-editor, .article"),
        .init(48, "ifeng", "凤凰新闻", "ifeng.com", "", "新闻", "^/c/([A-Za-z0-9]+)(?=/|$)", "div[class^=index_articleBox_] > div[class^=index_text_], .main_content, #main_content, .article-content"),
        .init(49, "guancha", "观察者网", "guancha.cn", "", "新闻", "_([0-9]+)\\.shtml$", ".content.all-txt, .all-txt"),
        .init(50, "zhidao", "百度知道", "zhidao.baidu.com", "", "问答", "^/question/([0-9]+/answer/[0-9]+(?=(?:\\.html)?$)|[0-9]+\\.html$)", ".target-text, .best-text, .best-answer, .line.content"),
        .init(51, "dianping", "大众点评", "dianping.com", "", "地点", "^/((?:shop|review)/[A-Za-z0-9]+)(?=/|$)", ".shop-info .address, .shop-info, .review-words, .brief-info"),
        .init(52, "meituan", "美团", "meituan.com", "dpurl.cn", "地点", "^/(?:i/)?(?:meishi|poi)/(?:album/)?([0-9]+)(?=/|$)", ".pic-cont, .shop-info, .details"),
        .init(53, "ctrip", "携程旅行", "ctrip.com", "t.ctrip.cn", "旅行", "^/(sight/[^/]+/[0-9]+)\\.html$", ".article-content, .detailModuleRef, .poi-detail"),
        .init(54, "mafengwo", "马蜂窝", "mafengwo.cn mafengwo.com", "mfw.cn", "旅行", "^/(hotel/feature/[0-9]+/[0-9]+|(?:i|poi)/[0-9]+\\.html)(?=/|$)", ".vc_article, ._j_content_box, .summary"),
        .init(55, "fliggy", "飞猪", "fliggy.com alitrip.com market.m.taobao.com/app/trip/rx-fliggy-geo/pages/detail", "", "旅行", "", ".fliggy-geo-article .fliggy-geo-article-body, .detail-content, .product-desc"),
        .init(56, "xiaoyuzhou", "小宇宙", "xiaoyuzhoufm.com", "", "播客", "^/((?:episode|podcast)/[a-zA-Z0-9]+)(?=/|$)", ".sn-content article, .episode-description, .show-notes"),
        .init(57, "ximalaya", "喜马拉雅", "ximalaya.com", "xima.tv", "播客", "^/((?:sound|album)/[0-9]+)(?=/|$)", ".sound-intro article.intro, .sound-intro, .album-intro, .rich-text"),
        .init(58, "netease-music", "网易云音乐", "music.163.com", "163cn.tv", "音乐", "", "p#album-desc-more, .n-cdplay .cnt, .f-brk.desc"),
        .init(59, "qqmusic", "QQ音乐", "y.qq.com music.qq.com", "c6.y.qq.com", "音乐", "/((?:songDetail|song|albumDetail)/[a-zA-Z0-9]+)(?=/|$)", ".album_detail .intro__content, .album_detail .about__cont"),
        .init(60, "lizhi", "荔枝FM", "lizhi.fm", "", "播客", "^/((?:voice|[0-9]+)/[0-9]+)(?=/|$)", ".text-base > .break-words, .audioDesc, .audio-info"),
        .init(61, "youtube", "YouTube", "youtube.com youtube-nocookie.com", "youtu.be", "视频", "^/(?:shorts/|embed/|live/)?([A-Za-z0-9_-]{11})(?=/|$)", "#description-inline-expander, #description"),
        .init(62, "tiktok", "TikTok", "tiktok.com", "vm.tiktok.com vt.tiktok.com", "视频", "^/@[^/]+/(?:video|photo)/([0-9]+)(?=/|$)", "[data-e2e=video-desc], [data-e2e=browse-video-desc], .tiktok-embed section"),
        .init(63, "x", "X", "x.com twitter.com", "", "帖子", "/status/([0-9]+)(?=/|$)", "article[data-testid=tweet]"),
        .init(64, "threads", "Threads", "threads.net threads.com", "", "帖子", "/(?:post|t)/([A-Za-z0-9_-]+)(?=/|$)", "[data-pressable-container] [dir=auto]"),
        .init(65, "instagram", "Instagram", "instagram.com", "instagr.am", "图文", "/(?:p|reel|reels|tv)/([A-Za-z0-9_-]+)(?=/|$)", "article"),
        .init(66, "facebook", "Facebook", "facebook.com", "fb.watch fb.me", "帖子", "/(?:posts|videos|reel)/([0-9]+)(?=/|$)", "[data-ad-preview=message]"),
        .init(67, "reddit", "Reddit", "reddit.com", "redd.it", "讨论", "/comments/([A-Za-z0-9]+)(?=/|$)", "shreddit-post [slot=text-body], .sitetable.linklisting .usertext-body, [data-test-id=post-content]"),
        .init(68, "pinterest", "Pinterest", "pinterest.com pinterest.co.uk pinterest.ca pinterest.jp", "pin.it", "图片", "/pin/(?:[^/]*--)?([0-9]+)(?=/|$)", "[data-test-id=main-pin-description-text], [data-test-id=pinDescription]"),
        .init(69, "tumblr", "Tumblr", "tumblr.com", "tmblr.co", "图文", "^/(?:post|[^/]+)/([0-9]+)(?=/|$)", "[data-timeline-id^=peepr-posts-] article, .post-body, .post-content"),
        .init(70, "snapchat", "Snapchat", "snapchat.com", "t.snapchat.com", "视频", "^/(?:@[A-Za-z0-9_.-]+/)?spotlight/([A-Za-z0-9_-]+)(?=/|$)", ".spotlight-description"),
        .init(71, "linkedin", "LinkedIn", "linkedin.com", "lnkd.in", "帖子", "/feed/update/urn:li:activity:([0-9]+)(?=/|$)", "article p.attributed-text-segment-list__content, .article-main__content, .commentary"),
        .init(72, "bluesky", "Bluesky", "bsky.app", "", "帖子", "^/profile/([^/]+/post/[A-Za-z0-9]+)(?=/|$)", "[data-testid=postText]"),
        .init(73, "mastodon", "Mastodon", "mastodon.social mastodon.online fosstodon.org mstdn.jp infosec.exchange hachyderm.io", "", "帖子", "^/@[^/]+/([0-9]+)(?=/|$)", ".status__content, .entry-content"),
        .init(74, "telegram", "Telegram", "t.me telegram.me", "", "帖子", "^/(?:s/)?([A-Za-z0-9_]+/[0-9]+)(?=/|$)", ".tgme_widget_message_text, .tgme_page_description"),
        .init(75, "discord", "Discord", "discord.com discordapp.com", "discord.gg", "讨论", "^/channels/([0-9]+/[0-9]+/[0-9]+)(?=/|$)", "[id^=message-content-]"),
        .init(76, "quora", "Quora", "quora.com", "", "问答", "", ".q-text .qu-truncateLines--6, .Answer .user_content"),
        .init(77, "medium", "Medium", "medium.com", "link.medium.com", "文章", "-([a-f0-9]{12})$", ".section-content, article"),
        .init(78, "substack", "Substack", "substack.com", "", "文章", "^/p/([^/]+)(?=/|$)", ".body.markup, .available-content"),
        .init(79, "wordpress", "WordPress", "wordpress.com wordpress.org", "wp.me", "文章", "", "#wpblog-post-body, .entry-content, .wp-block-post-content"),
        .init(80, "blogger", "Blogger", "blogspot.com blogger.com", "", "文章", "^/([0-9]{4}/[0-9]{2}/[^/]+)\\.html$", "[itemprop=articleBody], .post-body, .entry-content"),
        .init(81, "vimeo", "Vimeo", "vimeo.com", "", "视频", "^/(?:video/)?([0-9]+)(?=/|$)", ".description, [data-testid=description]"),
        .init(82, "dailymotion", "Dailymotion", "dailymotion.com", "dai.ly", "视频", "^/(?:video/)?(x[A-Za-z0-9]+)(?=/|$)", "div[class^=VideoInfoDescription__descriptionText_], [data-testid=video-description], .video-description"),
        .init(83, "twitch", "Twitch", "twitch.tv", "clips.twitch.tv", "视频", "^/((?:videos|clip)/[A-Za-z0-9_-]+)(?=/|$)", "[data-a-target=stream-title], .channel-info-content"),
        .init(84, "kick", "Kick", "kick.com", "", "视频", "^/([^/]+/(?:videos|clips)/[A-Za-z0-9_-]+)(?=/|$)", ".stream-info, .video-description"),
        .init(85, "niconico", "NicoNico", "nicovideo.jp", "nico.ms", "视频", "^/(?:watch/)?((?:sm|so|nm)[0-9]+)(?=/|$)", ".VideoDescription, [data-name=video-description]"),
        .init(86, "pixiv", "Pixiv", "pixiv.net", "pixiv.me", "图片", "/(?:artworks)/([0-9]+)(?=/|$)", "figcaption"),
        .init(87, "deviantart", "DeviantArt", "deviantart.com", "fav.me", "图片", "/art/[^/]*-([0-9]+)(?=/|$)", "#description .legacy-journal, [data-hook=description], .dev-description"),
        .init(88, "behance", "Behance", "behance.net", "be.net", "图片", "^/gallery/([0-9]+)(?=/|$)", ".project-modules, #project-modules"),
        .init(89, "dribbble", "Dribbble", "dribbble.com", "drbl.in", "图片", "^/shots/([0-9]+)(?:-|$)", ".shot-page-container, .shot-description, .shot-description-container"),
        .init(90, "flickr", "Flickr", "flickr.com", "flic.kr", "图片", "^/photos/[^/]+/([0-9]+)(?=/|$)", ".photo-desc, .description-content"),
        .init(91, "imgur", "Imgur", "imgur.com", "", "图片", "^/((?:a/|gallery/)?[A-Za-z0-9_-]+)(?=/|$)", ".Post-content, .post-image-description"),
        .init(92, "spotify", "Spotify", "open.spotify.com", "spotify.link spoti.fi", "音乐", "^/(?:intl-[a-z-]+/)?((?:episode|show|track|album|playlist)/[A-Za-z0-9]+)(?=/|$)", "[data-testid=description]"),
        .init(93, "soundcloud", "SoundCloud", "soundcloud.com", "on.soundcloud.com snd.sc", "音乐", "", ".listenInfo__description"),
        .init(94, "apple-podcasts", "Apple Podcasts", "podcasts.apple.com", "", "播客", "/id([0-9]+)(?=/|$)", "[data-testid=description], .product-hero-desc, .we-truncate"),
        .init(95, "goodreads", "Goodreads", "goodreads.com", "goodre.ad", "图书", "^/book/show/([0-9]+)(?:[.-]|$)", ".BookPageMetadataSection__description, #description, [data-testid=description]"),
        .init(96, "letterboxd", "Letterboxd", "letterboxd.com", "boxd.it", "影视", "^/film/([^/]+)(?=/|$)", "section.production-synopsis .review.body-text, .review.body-text, .truncate, .film-description"),
        .init(97, "imdb", "IMDb", "imdb.com", "imdb.to", "影视", "^/title/(tt[0-9]+)(?=/|$)", "[data-testid=plot] [data-testid=plot-l], [data-testid=storyline-plot-summary], [data-testid=plot], .plot_summary .summary_text"),
        .init(98, "myanimelist", "MyAnimeList", "myanimelist.net", "", "影视", "^/((?:anime|manga)/[0-9]+)(?=/|$)", "[itemprop=description], .synopsis"),
        .init(99, "anilist", "AniList", "anilist.co", "", "影视", "^/((?:anime|manga)/[0-9]+)(?=/|$)", ".description, .description-wrap"),
        .init(100, "trakt", "Trakt", "trakt.tv", "", "影视", "^/(movies/[a-zA-Z0-9_-]+|shows/[a-zA-Z0-9_-]+(?:/seasons/[0-9]+(?:/episodes/[0-9]+)?)?)/?$", "#overview[itemprop=description], .overview, #summary-wrapper"),
        .init(101, "github", "GitHub", "github.com", "git.io", "代码", "^/([^/]+/[^/]+(?:/(?:issues|pull|discussions)/[0-9]+|/commit/[a-f0-9]+)?)$", "#readme article, .repository-readme article, .js-issue-body .comment-body, article.markdown-body"),
        .init(102, "gitlab", "GitLab", "gitlab.com", "", "代码", "^/([^/]+/[^/]+/-/(?:issues|work_items|merge_requests)/[0-9]+)(?=/|$)", "#gitlab-issue-description, .home-panel-description [itemprop=description] .read-more-content, .file-content.md, .description .md, .project-description"),
        .init(103, "stackoverflow", "Stack Overflow", "stackoverflow.com", "", "问答", "^/(?:questions|q)/([0-9]+)(?=/|$)", "#question .s-prose, #question .post-text"),
        .init(104, "hackernews", "Hacker News", "news.ycombinator.com", "", "讨论", "", ".toptext, .titleline"),
        .init(105, "producthunt", "Product Hunt", "producthunt.com", "", "产品", "^/((?:products|posts)/[^/]+)(?=/|$)", "[data-test=post-description], .post-description"),
        .init(106, "devto", "DEV Community", "dev.to", "", "文章", "^/([^/]+/[^/]+)(?=/|$)", "#article-body, .crayons-article__body"),
        .init(107, "hashnode", "Hashnode", "hashnode.com hashnode.dev", "", "文章", "", ".reading-column .prose-reading, .article-content, .prose"),
        .init(108, "codepen", "CodePen", "codepen.io", "cdpn.io", "代码", "^/(?:editor/)?[^/]+/(?:pen|full|details)/([A-Za-z0-9]+|[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12})(?=/|$)", ".pen-description, .pen-details"),
        .init(109, "steam", "Steam Community", "steamcommunity.com", "", "游戏", "", ".workshopItemDescription, .guideTopDescription, .forum_op .content"),
        .init(110, "itch", "itch.io", "itch.io", "", "游戏", "^/([^/]+)$", ".formatted_description, .game_page .description"),
        .init(111, "google-maps", "Google Maps", "maps.google.com google.com/maps www.google.com/maps", "maps.app.goo.gl goo.gl/maps", "地点", "", "[itemprop=address], .place-description"),
        .init(112, "tripadvisor", "TripAdvisor", "tripadvisor.com tripadvisor.co.uk tripadvisor.cn tripadvisor.jp", "", "旅行", "^/((?:Hotel|Restaurant|Attraction)_Review-g[0-9]+-d[0-9]+)-", "[data-automation=aboutTheProperty], [data-automation=attraction-description], [itemprop=address]"),
        .init(113, "yelp", "Yelp", "yelp.com", "yelp.to", "地点", "^/biz/([^/]+)(?=/|$)", ".map-box-address address, [itemprop=address]"),
        .init(114, "amazon", "Amazon", "amazon.com amazon.cn amazon.co.jp amazon.co.uk amazon.ca amazon.de amazon.fr amazon.in amazon.it amazon.es amazon.com.au", "amzn.to a.co amzn.asia", "商品", "/(?:dp|gp/product)/([A-Z0-9]{10})(?=/|$)", "#bookDescription_feature_div .a-expander-content, #feature-bullets, #productDescription"),
        .init(115, "ebay", "eBay", "ebay.com ebay.co.uk ebay.de ebay.ca ebay.com.au", "ebay.us", "商品", "^/itm/(?:[^/]+/)?([0-9]+)(?=/|$)", ".ux-layout-section--features, .item-description"),
        .init(116, "etsy", "Etsy", "etsy.com", "etsy.me", "商品", "/listing/([0-9]+)(?=/|$)", "[data-id=description-text], #description #description-text, .listing-description"),
        .init(117, "wikipedia", "Wikipedia", "wikipedia.org", "w.wiki", "百科", "^/wiki/([^?#]+)(?=/|$)", "#mw-content-text .mw-parser-output, #mw-content-text, body.mw-parser-output"),
        .init(118, "fandom", "Fandom", "fandom.com wikia.com", "", "百科", "^/wiki/([^?#]+)(?=/|$)", ".mw-parser-output, #mw-content-text"),
        .init(119, "strava", "Strava", "strava.com", "strava.app.link", "运动", "^/((?:activities|routes|segments)/[0-9]+)(?=/|$)", ".activity-description, .segment-summary"),
        .init(120, "alltrails", "AllTrails", "alltrails.com", "", "旅行", "^/(?:(?:[a-z]{2}(?:-[a-z]{2})?)/)?(?:(?:widget|explore)/)?trail/([^/?#]+(?:/[^/?#]+)+)/?$", "[data-testid=trail-description], .trail-description"),
    ] + additional

    static let byName = Dictionary(uniqueKeysWithValues:all.map { ($0.name, $0) })
    private static let routes = all.flatMap { site in
        (site.domains + site.shortcuts).map { raw -> (String,String,PlatformDefinition) in
            let host = String(raw.prefix { $0 != "/" })
            return (host,String(raw.dropFirst(host.count)),site)
        }
    }.sorted { $0.0.count > $1.0.count }

    // Only hosts with an observed work path in the registry. A shared
    // parent domain does not make another subdomain a trusted redirect.
    static func isKuaishouShare(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return byName["快手"]?.domains.contains { $0.hasPrefix(host + "/fw/") } == true
    }

    public static func match(_ url:URL?) -> PlatformDefinition? {
        guard let url, url.web, url.port == nil || url.port == (url.scheme == "https" ? 443 : 80),
              let host = url.host?.lowercased(), !host.contains("..") else { return nil }
        for (suffix,prefix,site) in routes {
            guard host == suffix || (prefix.isEmpty && host.hasSuffix("." + suffix)) else { continue }
            if prefix.isEmpty || url.path == prefix || url.path.hasPrefix(prefix + "/") { return site }
        }
        return nil
    }

    /// Opt-in label for private content which has no publicly identifiable URL.
    static func provided(_ text:String) -> PlatformDefinition? {
        Inbox.privateSource(text).flatMap { byName[$0] }
    }
}
