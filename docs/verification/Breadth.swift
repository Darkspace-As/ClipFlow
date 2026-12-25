import Foundation
@testable import ClipCore
import Intake

// Only run on the public examples in samples/*.tsv. Never emit page text, tokens or redirect URLs.
private final class Probe: WebClient {
    var transport = "none"
    var documentOnly = false
    var localOnly = false
    var attemptedAccess = false
    func get(_ url:URL, image:Bool) async throws -> Fetch {
        if documentOnly || localOnly { attemptedAccess = true; throw Problem("主动摘录不能请求网络") }
        do {
            let reply = try await PublicWeb().get(url,image:image)
            if !image {
                let method = ["stackoverflow.com","gitlab.com"].contains(reply.finalURL.host) ? "api" : "oembed"
                switch reply.type {
                case "application/pdf": transport = "pdf"
                case "application/json": transport = method
                case "application/rss+xml": transport = "rss"
                case "application/atom+xml": transport = "atom"
                default: transport = "html"
                }
            }
            return reply
        } catch {
            if !image {
                let e = error as NSError
                transport = e.domain == NSURLErrorDomain ? "network\(e.code)" : "unavailable"
            }
            throw error
        }
    }
    func picture(_ url:URL,page:URL?) async throws -> Fetch {
        if documentOnly || localOnly { attemptedAccess = true; throw Problem("主动摘录不能请求图片") }
        return try await PublicWeb().picture(url,page:page)
    }
}

@main struct Breadth {
    static func require(_ condition:Bool, line:Int = #line) throws {
        if !condition { throw Problem("校验失败，Breadth.swift 第 \(line) 行") }
    }
    static func main() async throws {
        let args = CommandLine.arguments
        let env = ProcessInfo.processInfo.environment
        // Never open a previous live receipt for truncation before a rerun.
        let reportURL = env["CLIPFLOW_REPORT_FILE"].map { URL(fileURLWithPath:$0) }
        if let output = reportURL, output.pathExtension != "json" || FileManager.default.fileExists(atPath:output.path) {
            FileHandle.standardError.write(Data("Choose a new .json report path.\n".utf8))
            exit(9)
        }
        // Keep the exact historical permalink when replaying old HTML. A
        // plaintext HTTP URL is never permission to contact the origin.
        let fileInput = env["CLIPFLOW_DOCUMENT_FILE"]
        let routeType = fileInput.map { URL(fileURLWithPath:$0).pathExtension } ?? ""
        let routeFile = ["gpx","kml"].contains(routeType)
        let archival = (routeFile || (fileInput ?? env["CLIPFLOW_HTML_FILE"])?.hasSuffix(".html") == true) &&
            env["CLIPFLOW_IMAGES"] != "1" && env["CLIPFLOW_RENDERED"] != "1" && env["CLIPFLOW_LIVE"] != "1"
        guard args.count == 4, let number = Int(args[1]), let url = URL(string:args[2]), url.web,
              url.scheme == "https" || env["CLIPFLOW_EXCERPT_FILE"] != nil || archival,
              let platform = PlatformRegistry.match(url), platform.number == number else { exit(2) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:dir) }
        let inbox = Inbox(root:dir)
        let probe = Probe()
        let selection = env["CLIPFLOW_EXCERPT_FILE"]
        let share = env["CLIPFLOW_SHARE_FILE"]
        let files = env["CLIPFLOW_ATTACHMENT"].map { [URL(fileURLWithPath:$0)] } ?? []
        let lib = Library(inbox:inbox,web:probe)
        let loaded = env["CLIPFLOW_PAGE_FILE"]
        let id: UUID
        if let loaded {
            try require(fileInput == nil && selection == nil && share == nil && files.isEmpty &&
                        env["CLIPFLOW_HTML_FILE"] == nil && env["CLIPFLOW_LIVE"] == nil && env["CLIPFLOW_IMAGES"] == nil)
            probe.transport = "rendered"
            let html = try String(contentsOfFile:loaded,encoding:.utf8)
            var clip = Clip()
            clip.platform = platform.name
            clip.original = args[2]
            clip.sourceID = PageAdapter.forURL(url).contentID(url)
            let page = try RenderedPage.checked(["url":args[2],"html":html],before:url,after:url,clip:clip)
            id = try await lib.enqueuePage(page,for:clip)
        } else if let share {
            try require(fileInput == nil && selection == nil && files.isEmpty && env["CLIPFLOW_HTML_FILE"] == nil &&
                        env["CLIPFLOW_READABLE_FILE"] == nil && env["CLIPFLOW_LIVE"] != "1" && env["CLIPFLOW_IMAGES"] != "1")
            probe.localOnly = true
            probe.transport = "share-text"
            let receipt = try inbox.start()
            receipt.input.text = try String(contentsOfFile:share,encoding:.utf8)
            receipt.input.link = Inbox.links(receipt.input.text).first
            receipt.input.sourceOnly = true
            id = try receipt.commit()
        } else if let fileInput {
            try require(archival && selection == nil && files.isEmpty && env["CLIPFLOW_HTML_FILE"] == nil &&
                        env["CLIPFLOW_READABLE_FILE"] == nil && env["CLIPFLOW_LOCAL_LINK"] != "1")
            probe.documentOnly = true
            probe.transport = routeFile ? routeType + "-file" : "html-file"
            let receipt = try inbox.start()
            try receipt.copy(URL(fileURLWithPath:fileInput))
            id = try receipt.commit()
        } else if let selection {
            try require(env["CLIPFLOW_HTML_FILE"] == nil)
            let text = try String(contentsOfFile:selection,encoding:.utf8)
            probe.localOnly = true
            probe.transport = "excerpt"
            id = try inbox.enqueueExcerpt(source:args[2],text:text,attachments:files,
                via:env["CLIPFLOW_VIA"],screenshots:env["CLIPFLOW_SCREENSHOT"] == "1")
        } else {
            try require(files.isEmpty)
            probe.localOnly = env["CLIPFLOW_LOCAL_LINK"] == "1"
            if probe.localOnly { probe.transport = "shared-url" }
            let receipt = try inbox.start()
            receipt.input.text = "「" + args[2] + "」"
            receipt.input.link = Inbox.links(receipt.input.text).first
            if let path = env["CLIPFLOW_READABLE_FILE"] {
                // Full original-page text projection only. No fabricated DOM,
                // injected headings, author, hints, selections or HTML markup.
                try require(env["CLIPFLOW_HTML_FILE"] == nil && !probe.localOnly && env["CLIPFLOW_IMAGES"] != "1")
                let raw = try String(contentsOfFile:path,encoding:.utf8)
                receipt.input.html = raw.replacingOccurrences(of:"&",with:"&amp;")
                    .replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
                probe.transport = "readable"
            }
            if let path = env["CLIPFLOW_HTML_FILE"] {
                let data = try Data(contentsOf:URL(fileURLWithPath:path))
                if path.hasSuffix(".xml") {
                    guard let card = PublicFeed.decode(data,source:url) else { exit(4) }
                    receipt.input.html = String(decoding:card.data,as:UTF8.self)
                    probe.transport = "offline-feed"
                } else if path.hasSuffix(".json") {
                    guard let card = EmbedCard.decode(data,source:url) else { exit(4) }
                    receipt.input.html = String(decoding:card.data,as:UTF8.self)
                    probe.transport = number == 103 ? "offline-api" : "offline-oembed"
                } else {
                    guard let html = WebAccess.decode(data) else { exit(4) }
                    receipt.input.html = html
                    probe.transport = env["CLIPFLOW_RENDERED"] == "1" ? "rendered" : "offline"
                }
            }
            id = try receipt.commit()
        }
        guard let incoming = try inbox.list().first, incoming.id == id, incoming.link == (probe.documentOnly ? nil : args[2]) else { exit(3) }
        var options = Options()
        options.pictures = env["CLIPFLOW_IMAGES"] == "1"
        options.mode = .first
        options.commentPageBudget = 1
        let c = try await lib.processReceipt(incoming,options:options)
        if loaded != nil {
            try require(incoming.forceVersion == true && incoming.renderedURL == args[2])
            try require(c.provenance == "用户确认的已加载网页" && c.sourceID == incoming.resolvedPostID)
        }
        try require(!probe.attemptedAccess)
        let preview = try await lib.preview(id)
        try require(preview?.markdown == c.markdown && c.platformID == platform.id)
        if routeFile {
            try require(number == 120 && c.original == nil && c.canonical == nil && c.sourceID == nil)
            try require(c.adapter == routeType + "/1" && c.published == nil && c.title == args[3].components(separatedBy:"|").first)
        } else if probe.documentOnly, c.original != args[2] {
            // File metadata may contain a checksum, fragment or fewer share tags.
            // Never inject the sample URL. Require the same host, path and stable ID.
            guard let original = c.original, let fileURL = URL(string:original),
                  fileURL.host == url.host, fileURL.path == url.path,
                  let key = PageAdapter.forURL(url).contentID(url), key == c.sourceID else { exit(9) }
        } else { try require(c.original == args[2]) }
        let saved = try await lib.save(c)
        let reopened = Library(inbox:Inbox(root:dir))
        let rows = try await reopened.entries()
        try require(rows.count == 1 && rows[0].id == saved.id && rows[0].displayBody == c.markdown)
        try require(Clip.catalog(rows,folder:.platform(platform.name),search:platform.name).count == 1)
        let zip = try await reopened.export(saved,zipped:true)
        defer { try? FileManager.default.removeItem(at:zip.deletingLastPathComponent()) }
        let dest = Library(inbox:Inbox(root:dir.appendingPathComponent("independent")))
        let copy = try await dest.restore(zip)
        let folder = dest.saved(copy.id)
        let checked = try BundleIO.check(folder)
        let md = try String(contentsOf:folder.appendingPathComponent("article.md"),encoding:.utf8)
        try require(checked.title == c.title && checked.original == c.original && checked.canonical == c.canonical)
        try require(checked.uploadedText == c.uploadedText && checked.sourceDetails == c.sourceDetails)
        if let facts = checked.sourceDetails {
            try require(md.contains(Clip.sharedLiteral(facts)))
            try require(checked.matches(facts))
        }
        if let uploaded = c.uploadedText { try require(md.contains(uploaded)) }
        try require(checked.sourceID == c.sourceID && checked.platformID == c.platformID && checked.category == c.category)
        try require(checked.markdown == c.markdown && checked.author == c.author && checked.publishedText == c.publishedText)
        try require(checked.handle == c.handle && checked.profile == c.profile)
        if probe.transport == "offline-oembed", c.platformID == "reddit", c.sourceID == "1s7onkx" {
            try require(checked.author == "fatbobman3000" && checked.handle == "fatbobman3000")
            try require(checked.profile == "https://www.reddit.com/user/fatbobman3000/")
            try require(checked.markdown == "r/swift" && checked.bodyResult == .partial)
            try require(checked.comments.isEmpty && !md.contains("widgets.js"))
        }
        try require(checked.unloadedImages == c.unloadedImages)
        if let count = checked.unloadedImages {
            try require(count > 0 && checked.results["images"] == .partial && checked.summary.contains("未加载"))
            try require(md.contains("正文另有 \(count) 处图片未加载"))
        }
        if probe.transport == "rendered", c.platformID == "miyoushe" {
            if c.sourceID == "ys/article/31967411" {
                try require(checked.title == "《原神》「壁纸放送」" && checked.author == "提瓦特徒步团")
                try require(checked.publishedText == "2022-11-24" && checked.modifiedText?.contains("2023-03-23") == true)
                try require(checked.handle == "75379477" && checked.markdown.contains("游戏宣传图"))
                let photos = checked.pictures.filter { $0.role == .image }
                try require([1,4].contains(photos.count) && (checked.unloadedImages ?? 0) + photos.count == 4)
                try require(photos.allSatisfy { md.contains("](" + ($0.path ?? $0.source ?? "") + ")") })
            }
            if c.sourceID == "ys/article/4957262" { try require(checked.handle == "81866909") }
            if c.sourceID == "ys/article/60287844" { try require(checked.handle == "75276550") }
            if c.sourceID == "ys/article/79329515" {
                try require(checked.handle == "75276550" && checked.author == "原神米游姬")
                try require(checked.publishedText == "11-04" && checked.published == nil)
                try require(checked.markdown.contains("护身符") && checked.markdown.contains("联系客服"))
                try require(checked.pictures.filter { $0.role != .icon }.count == 2)
            }
        }
        if probe.documentOnly || env["CLIPFLOW_REQUIRE_BODY"] == "1" {
            switch (c.platformID, c.sourceID) {
            case ("tripadvisor","Attraction_Review-g297463-d508982"), ("tripadvisor","Attraction_Review-g308272-d311592"):
                let museum = checked.sourceID?.hasSuffix("311592") == true
                try require(checked.title == (museum ? "上海博物馆" : "武侯祠"))
                try require(checked.markdown.contains(museum ? "人民大道201号" : "武侯祠大街231号"))
                try require(checked.markdown.contains("分类 · ") && checked.markdown.contains("外文名 · "))
                try require(checked.bodyResult == .partial && checked.published == nil && checked.comments.isEmpty)
                try require(checked.pictures.count == 10 && Set(checked.pictures.compactMap(\.source)).count == 10)
                for (index, image) in checked.pictures.enumerated() {
                    try require(image.role == .image && image.order == index)
                    try require(md.contains("](" + (image.path ?? image.source ?? "") + ")"))
                }
            case ("nga","event/20260305reverse"):
                try require(checked.category == "活动" && checked.title.contains("重返未来"))
                try require(checked.markdown.contains("2026-03-05") && checked.markdown.contains("2026-04-09"))
                try require(!checked.markdown.contains("兑换码") && !checked.markdown.contains("我的积分"))
                try require(checked.comments.isEmpty && checked.publishedText == nil && checked.bodyResult == .partial)
            case ("wikipedia","en.wikipedia.org/Eiffel_Tower"):
                try require(checked.title == "Eiffel Tower" && checked.category == "百科")
                try require(checked.matches("CC BY-SA 4.0") && checked.markdown.contains("Champ de Mars"))
                try require(checked.markdown.contains("Tokyo Tower") && checked.author != nil)
                try require(checked.publishedText != nil && checked.bodyResult == .saved)
            case ("trakt","movies/kung-fury-2015"):
                try require(checked.sourceDetails?.hasPrefix("导演 David Sandberg · 上映 May 28, 2015 · 片长 31 mins · 类型 Action、Comedy、Fantasy、Science Fiction") == true)
                try require(checked.matches("Jorma Taccone") && checked.matches("Hackerman"))
                try require(checked.matches("David Sandberg") && checked.publishedText == nil)
                try require(checked.markdown.lowercased().contains("kung fu master"))
            case ("trakt","changelog/rocket-trakt-product-update-november-2026"):
                try require(checked.title.contains("November 2026") && checked.author == "Trakt")
                try require(checked.published != nil && checked.category == "文章")
                try require(checked.markdown.contains("Mixtape") && checked.markdown.contains("Jellyfin"))
                try require(checked.markdown.contains("happy watching") && !checked.markdown.contains("Powered by Featurebase"))
                try require(checked.pictures.count == 6 && checked.pictures.allSatisfy { $0.role == .image })
            case ("heybox", "65ea71f5262c") where probe.transport == "rendered":
                try require(checked.author == "电浆落独游工作室" && checked.title.contains("周边两天"))
                try require(checked.markdown.contains("并未对游戏放弃") && checked.markdown.contains("上万下载"))
                try require(checked.sourceDetails == "原帖话题 · 余烬列车、Gal游戏综合区、单机游戏")
                try require(checked.comments.count == 3 && checked.pictures.count >= 4)
                try require(checked.pictures.filter { $0.role == .thumbnail }.count == 3)
            case ("heybox", "game/1238810"):
                try require(checked.title == "战地风云5" && checked.category == "游戏" && checked.bodyResult == .partial)
                try require(checked.markdown.contains("Battlefield") && checked.markdown.contains("主游戏"))
                try require(!checked.markdown.contains("历史最低") && !checked.markdown.contains("评分"))
                try require(checked.author == nil && checked.published == nil && checked.comments.isEmpty)
                try require(checked.pictures.map(\.role) == [.cover] + Array(repeating:.image,count:11))
                try require(!checked.assets.contains { $0.role == .video || $0.source?.contains("movie.") == true })
                try require(checked.pictures[1].source?.contains("/ss_73a21e43") == true)
            case ("vimeo", "1084537"):
                try require(["oembed","offline-oembed"].contains(probe.transport))
                try require(checked.title == "Big Buck Bunny" && checked.author == "Blender")
                try require(checked.profile == "https://vimeo.com/yourown3dsoftware")
                try require(checked.uploadedText == "2008-05-29 05:08:02" && checked.published == nil)
                try require(checked.markdown.contains("giant rabbit") && checked.bodyResult == .partial)
                try require(checked.pictures.map(\.role) == [.thumbnail])
                try require(checked.assets.contains { $0.role == .video && $0.path == nil && $0.source == args[2] })
                if probe.transport == "oembed" { try require(checked.provenance == "官方 oEmbed 公开资料") }
            case ("ebay", "topic/470601"):
                try require(checked.title == "Combined shipping questions" && checked.category == "讨论")
                try require(checked.author == "krskvl_9" && checked.published != nil)
                try require(checked.markdown.contains("potential buyer") && checked.markdown.contains("automatically fix"))
                try require(checked.comments.count == 4 && !checked.markdown.contains("View listings"))
            case ("yelp", "blog/community/a-yelp-elites-guide-to-comics-conventions-and-collectibles-in-socal"):
                try require(checked.title.contains("collectibles in SoCal") && checked.author == "Quintin Ellis Jr.")
                try require(checked.published != nil && checked.category == "文章")
                try require(checked.markdown.contains("Cosplay all day") && checked.markdown.contains("Collection for more finds"))
                try require(checked.pictures.map(\.role) == [.cover] + Array(repeating:.image,count:6))
                try require(!checked.markdown.contains("Share This") && !checked.markdown.contains("Blog-author-block"))
            case ("ebay", "381228738769"):
                try require(checked.sourceDetails == "成色 New · 页面标价 349.99 USD · 品牌 Best Choice Products · 制造商零件号 SKY1854")
                try require(checked.matches("SKY1854"))
                try require(checked.matches("349.99") && checked.author == "bestchoiceproducts")
                try require(checked.profile == "https://www.ebay.com/usr/bestchoiceproducts")
                try require(checked.title.hasPrefix("Outdoor Wicker") && checked.title.hasSuffix("Wicker Couch"))
            case ("yelp", "boba-guys-san-francisco-4"):
                try require(checked.sourceDetails?.contains("Bubble Tea") == true && checked.matches("967-2622"))
                try require(checked.markdown.contains("3491") && checked.author == nil)
                try require(checked.matches("4.0（906 条评价）") && checked.comments.isEmpty)
                try require(checked.matches("价位 $") && checked.matches("Mon Closed") && checked.matches("Fri 12:00 pm - 10:00 pm"))
                try require(!checked.matches("Open now"))
            case ("codepen", "wrPKgL"):
                try require(checked.matches("purnama_A") && checked.matches("wrPKgL"))
                try require(checked.handle == "purnama_A" && checked.bodyResult == .partial)
                try require(checked.canonical == "https://codepen.io/purnama_A/pen/wrPKgL")
                try require(checked.pictures.filter { $0.role != .icon }.map(\.role) == [.thumbnail] && checked.markdown.contains("drag and drop"))
            case ("dribbble", "18895539"):
                // The share preprocessor removes all scripts, including the
                // companion video's JSON-LD. Never infer the missing timestamp.
                let detail = probe.transport == "rendered" ? "分享预览图 1600 × 1200" :
                    "分享预览图 1600 × 1200 · 配套视频上传时间 2022-07-26 10:51:36 -0400"
                try require(checked.sourceDetails == detail)
                try require(checked.publishedText == nil && checked.uploadedText == nil)
                try require(checked.author == "Phenomenon Studio" && checked.handle == "phenomenonstudio")
                try require(checked.profile == "https://dribbble.com/phenomenonstudio" && checked.pictures.filter { [.image,.cover,.thumbnail].contains($0.role) }.count == 7)
            case ("zhidao", "daily/4076"):
                try require(checked.title == "穿越地心，需要多久？" && checked.author == "科学世界")
                try require(checked.publishedText == "2015-03-30" && checked.category == "文章")
                try require(checked.markdown.contains("地球大炮") && checked.markdown.contains("简谐振动"))
                try require(checked.markdown.contains("Adrian Cho") && !checked.markdown.contains("特别声明"))
                try require(checked.pictures.map(\.role) == [.cover] + Array(repeating:.image,count:7))
            case ("dribbble", "story/2024/06/10/work-in-progress-part-1"):
                try require(checked.title.hasPrefix("Work In Progress, Part 1") && checked.category == "文章")
                try require(checked.author == "Constantine Anastasakis" && checked.publishedText == "Jun 10, 2024")
                try require(checked.markdown.contains("Designer Search") && checked.markdown.contains("Around 3%"))
                try require(!checked.markdown.contains("More in this category") && !checked.markdown.contains("stories@dribbble.com"))
                try require(checked.pictures.map(\.role) == [.cover] + Array(repeating:.image,count:4))
            case ("codepen", "episode/2022/02/02/353-with-louis-hoebregts"):
                try require(checked.title == "353: With Louis Hoebregts" && checked.author == nil)
                try require(checked.category == "播客" && checked.published != nil && checked.bodyResult == .partial)
                try require(checked.markdown.contains("/pen/ynzCu") && checked.markdown.contains("/pen/WNxOvjo"))
                try require(!checked.markdown.contains("WooCommerce") && !checked.markdown.contains("Transcript"))
                try require(!checked.markdown.contains(".mp3") && !checked.assets.contains(where:{ $0.role != .document }))
            case ("guancha", "913893"):
                try require(checked.author == "夏曼波" && checked.publishedText == "2026-12-25 11:21:41")
                try require(checked.published != nil && checked.markdown.contains("方向盘加热"))
            case ("zhidao", "1551795850018152027/answer/4494525567"):
                try require(checked.title == "带父母旅行需要注意什么？" && checked.matches("4494525567"))
                try require(checked.author == "繁星" && checked.publishedText == "2023-10-12")
                try require(checked.markdown.hasPrefix("刚刚过去") && !checked.markdown.contains("展开全部"))
                try require(checked.markdown.contains("带父母旅行") && checked.handle != nil)
                try require(checked.profile == "https://zhidao.baidu.com/usercenter?uid=" + (checked.handle ?? ""))
            case ("reddit", "1bbbwk") where checked.markdown.contains("PyPI"):
                try require(checked.author == nil && checked.published?.timeIntervalSince1970 == 1_364_669_184)
            default: break
            }
        }
        if c.platformID == "kuaishou", c.sourceID == "3xqensd76nig6nw", probe.documentOnly || env["CLIPFLOW_REQUIRE_BODY"] == "1" {
            try require(checked.author == "丨狐说" && checked.title == checked.markdown)
            try require(checked.markdown.contains("老铁说热点") && checked.markdown.contains("黑色导弹"))
            if probe.transport == "rendered" {
                try require(checked.published == nil && checked.assets.count == 1)
            } else {
                try require(checked.markdown.count == 56)
                try require(abs((checked.published?.timeIntervalSince1970 ?? 0) - 1_787_725_917.167) < 1)
                try require(checked.assets.filter { $0.role == .cover && $0.path == nil }.count == 1)
            }
            try require(checked.assets.filter { $0.role == .video && $0.source == args[2] && $0.path == nil }.count == 1)
            try require(checked.comments.isEmpty && !md.contains("share_info") && !md.contains(".mp4"))
        }
        if c.platformID == "tencent-video", c.sourceID == "p3353dbvy6v", env["CLIPFLOW_REQUIRE_BODY"] == "1" {
            try require(checked.title == "一分钟了解企业微信" && checked.author == "企业微信")
            try require(checked.published == nil && checked.uploadedText == "2022年8月23日")
            try require(checked.markdown.contains("2022年8月23日") && !checked.markdown.contains("undefined"))
            try require(checked.assets.filter { $0.role == .cover }.count == 1)
            try require(checked.assets.contains { $0.role == .video && $0.path == nil && $0.source == args[2] })
        }
        if c.platformID == "alltrails", args[2].contains("/widget/trail/"), env["CLIPFLOW_REQUIRE_BODY"] == "1" {
            let dunn = checked.sourceID == "canada/british-columbia/dunn-peak"
            if dunn || checked.sourceID == "canada/alberta/skyline-trail-jasper" {
                try require(checked.title == (dunn ? "Dunn Peak" : "Skyline Trail"))
                try require(checked.markdown.contains(dunn ? "Thompson-Nicola" : "Improvement District"))
                try require(checked.markdown.contains(dunn ? "Dunn Peak Protected Area" : "Jasper National Park"))
                try require(checked.bodyResult == .partial && checked.modified != nil && checked.published == nil)
                try require(checked.comments.isEmpty && checked.assets.isEmpty && checked.author == nil)
                try require(!md.contains("data-react-props") && !md.contains("mapboxToken"))
            }
        }
        if c.platformID == "netease-news", c.sourceID == "DJQAO7CH0518EC74", env["CLIPFLOW_REQUIRE_BODY"] == "1" {
            let pictures = checked.assets.filter { $0.role == .image }
            try require(checked.handle == "T1491550299928" && checked.author == "程序员客栈官方账号")
            try require(checked.published != nil && checked.markdown.contains("必须把工作完成"))
            try require(!checked.markdown.contains("查看精彩图片") && pictures.count == 3)
            try require(pictures.allSatisfy { image in
                guard let url = image.path ?? image.source else { return false }
                return md.contains("](" + url + ")")
            })
        }
        if c.platformID == "xueqiu", c.sourceID == "9987866486/25985813", probe.documentOnly || env["CLIPFLOW_REQUIRE_BODY"] == "1" {
            try require(checked.handle == "9987866486" && checked.author == "雷公资本")
            try require(checked.published?.timeIntervalSince1970 == 1383582814)
            try require(checked.modified?.timeIntervalSince1970 == 1398730603)
            try require(checked.markdown.contains("欢迎探讨") && checked.comments.isEmpty)
        }
        if c.platformID == "chiphell", c.sourceID == "2904948", probe.documentOnly || env["CLIPFLOW_REQUIRE_BODY"] == "1" {
            try require(checked.handle == "93798" && checked.published != nil)
            try require(checked.markdown.contains("家庭版潮汐") && checked.comments.isEmpty)
            let images = checked.assets.filter { $0.role == .image }
            try require(images.count == 8 && images.allSatisfy { image in
                guard let source = image.source, source.hasPrefix("https://static.chiphell.com/forum/") else { return false }
                return md.contains(image.path ?? source)
            })
        }
        let heading = c.excerptOnly == true
            ? c.title.replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:"![",with:"!&#91;")
            : c.title
        try require(md.contains(heading) && (c.markdown.isEmpty || md.contains(c.markdown)))
        try require(checked.comments.map(\.id) == c.comments.map(\.id) && checked.comments.map(\.parent) == c.comments.map(\.parent))
        try require(checked.assets.map(\.source) == c.assets.map(\.source) && checked.assets.map(\.path) == c.assets.map(\.path))
        for asset in checked.assets {
            if let path = asset.path {
                let bytes = try Data(contentsOf:folder.appendingPathComponent(path))
                let source = try Data(contentsOf:reopened.saved(saved.id).appendingPathComponent(path))
                try require(!bytes.isEmpty && source == bytes)
            }
        }
        func hit(_ text:String) -> Bool {
            args[3].split(separator:"|").contains { text.localizedCaseInsensitiveContains(String($0)) }
        }
        if ["rss","atom","offline-feed"].contains(probe.transport) {
            try require(checked.provenance == c.provenance && c.bodyResult == .partial)
            try require(checked.author != nil && checked.sourceID != nil)
            if number == 57 {
                try require(checked.published == nil && checked.publishedText == nil && checked.sourceID?.hasPrefix("album/") == true)
                try require(checked.assets.allSatisfy { $0.role == .cover })
                if probe.transport == "rss" { try require(checked.provenance == "喜马拉雅公开 RSS 专辑简介") }
            } else {
                try require(checked.published != nil)
                if probe.transport != "offline-feed" {
                    try require(checked.provenance.contains(number == 77 ? "RSS" : "Atom"))
                }
            }
        }
        if probe.documentOnly || env["CLIPFLOW_REQUIRE_BODY"] == "1" {
            guard let key = args[3].split(separator:"|").first(where:{ checked.markdown.localizedCaseInsensitiveContains(String($0)) }) else { exit(7) }
            let restored = try await dest.entries()
            try require(Clip.catalog(restored,folder:.platform(platform.name),search:String(key)).count == 1)
        }
        if probe.transport == "readable" {
            try require(c.excerptOnly != true && c.selection == nil && c.bodyResult == .partial)
            try require(c.warnings.contains(where:{ $0.contains("可见分区") }) && hit(checked.markdown))
            let keyword = args[3].split(separator:"|").first(where:{ checked.markdown.localizedCaseInsensitiveContains(String($0)) })!
            let restored = try await dest.entries()
            try require(Clip.catalog(restored,folder:.platform(platform.name),search:String(keyword)).count == 1)
        }
        if share != nil {
            try require(checked.provenance == "分享附文" && checked.title == args[3] && checked.original == args[2])
            try require(checked.bodyResult == .skipped && checked.markdown.isEmpty && checked.assets.isEmpty)
            try require(checked.sharedText == incoming.text && md.contains(incoming.text))
            let restored = try await dest.entries()
            try require(Clip.catalog(restored,folder:.platform(platform.name),search:args[3]).count == 1)
        } else if probe.localOnly {
            try require(checked.provenance == c.provenance && checked.bodyResult == .partial && hit(checked.markdown))
            if selection != nil {
                try require(checked.excerptOnly == true && checked.selection == incoming.selection)
                try require(checked.excerptSource == env["CLIPFLOW_VIA"])
                if let via = checked.excerptSource { try require(md.contains(via)) }
                if env["CLIPFLOW_SCREENSHOT"] == "1" { try require(checked.assets.first?.role == .screenshot) }
                try require(md.contains("选文（非全文）") && checked.assets.count == files.count)
                for (file,asset) in Swift.zip(files,checked.assets) {
                    guard let path = asset.path else { exit(5) }
                    let bytes = try Data(contentsOf:folder.appendingPathComponent(path))
                    let original = try Data(contentsOf:file)
                    try require(bytes == original && md.contains(path))
                }
            }
            let keyword = args[3].split(separator:"|").map(String.init).first { checked.markdown.localizedCaseInsensitiveContains($0) }!
            let restored = try await dest.entries()
            try require(Clip.catalog(restored,folder:.platform(platform.name),search:keyword).count == 1)
        }
        let art = c.assets.filter { [.image,.cover,.thumbnail].contains($0.role) }
        var report:[String:Any] = [
            "number":number,"platform":platform.id,"transport":probe.transport,"kind":c.category,
            "title":hit(c.title),"body":hit(c.markdown),"length":c.markdown.count,"result":c.bodyResult.rawValue,
            "author":c.author != nil,"time":c.publishedText != nil,"id":c.sourceID != nil,
            "images":art.count,"saved":art.filter { $0.path != nil }.count,"attempted":options.pictures,
            "video":c.assets.contains { $0.role == .video },"comments":c.comments.count,"zip":true
        ]
        if env["CLIPFLOW_MEDIA_AUDIT"] == "1" {
            let photos = art.filter { $0.role == .image || $0.role == .thumbnail }
            report["inline"] = photos.count
            report["unloaded"] = checked.unloadedImages ?? 0
            report["imageResult"] = checked.results["images"]?.rawValue
            report["files"] = try art.compactMap { asset -> [String:Any]? in
                guard let path = asset.path else { return nil }
                let bytes = try Data(contentsOf:folder.appendingPathComponent(path)).count
                return ["role":asset.role.rawValue,"order":asset.order,"bytes":bytes,
                        "sha256":try Record(path,in:folder).sha256]
            }
        }
        if loaded != nil {
            report["network"] = false
            report["entry"] = "enqueuePage"
        }
        if let fileInput {
            let documents = checked.assets.filter { $0.role == .document }
            guard checked.provenance == (routeFile ? "用户导入 " + routeType.uppercased() : "用户导入 HTML"), documents.count == 1,
                  let path = documents.first?.path, md.contains(path),
                  try Data(contentsOf:folder.appendingPathComponent(path)) == Data(contentsOf:URL(fileURLWithPath:fileInput))
            else { exit(8) }
            report["network"] = false
            report["sha256"] = try Record(path,in:folder).sha256
        }
        if probe.transport == "pdf" {
            guard checked.assets.count == 1, let asset = checked.assets.first, asset.role == .document,
                  let path = asset.path, asset.source == args[2], md.contains(path) else { exit(6) }
            let record = try Record(path,in:folder)
            try require(record.sha256 == args[3])
            report["sha256"] = record.sha256
            report["localBytes"] = record.size
        }
        if probe.localOnly {
            report["network"] = false
            report["attachments"] = checked.assets.count
            report["localBytes"] = checked.assets.reduce(0) { $0 + ($1.size ?? 0) }
        }
        try require(checked.contentRule == c.contentRule)
        if env["CLIPFLOW_TRACE_RULE"] == "1" { report["rule"] = checked.contentRule ?? "unrecorded" }
        var encoded = try JSONSerialization.data(withJSONObject:report,options:.sortedKeys)
        encoded.append(0x0a)
        if let reportURL {
            do { try encoded.write(to:reportURL,options:.withoutOverwriting) }
            catch {
                FileHandle.standardError.write(Data("Could not create a new report.\n".utf8))
                exit(9)
            }
        }
        FileHandle.standardOutput.write(encoded)
    }
}
