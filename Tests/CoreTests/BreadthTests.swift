import Foundation
import Intake
import XCTest
@testable import ClipCore

final class BreadthTests:XCTestCase {
    private func site(_ address:String) -> PlatformDefinition? { PlatformRegistry.match(URL(string:"https://" + address)) }

    func testPublicIssueRequiresTheSameProjectAndPublicStatus() throws {
        let url = try XCTUnwrap(URL(string:"https://gitlab.com/open/tool/-/work_items/11"))
        XCTAssertEqual(EmbedCard.request(for:url)?.absoluteString,"https://gitlab.com/api/v4/projects/open%2Ftool/issues/11")
        XCTAssertNil(EmbedCard.request(for:url.appending(queryItems:[URLQueryItem(name:"private",value:"1")])))
        func issue(_ project:String, _ confidential:Bool) throws -> Fetch? {
            let row:[String:Any] = ["confidential":confidential,"iid":11,"title":"Title",
                "description":"Body<!-- notes --><script>test</script>",
                "web_url":"https://gitlab.com/\(project)/tool/-/issues/11"]
            return EmbedCard.decode(try JSONSerialization.data(withJSONObject:row),source:url)
        }
        XCTAssertNil(try issue("another",false))
        XCTAssertNil(try issue("open",true))
        let page = try XCTUnwrap(issue("open",false))
        let html = String(decoding:page.data,as:UTF8.self)
        XCTAssertTrue(html.contains("Body"))
        XCTAssertFalse(html.contains("<script>") || html.contains("notes"))
    }

    func testRoutesAndPublicSampleInventory() throws {
        let all = PlatformRegistry.all
        XCTAssertEqual(all.map(\.number), Array(1...129))
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        XCTAssertEqual(Set(all.map(\.name)).count, all.count)
        let base = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("docs/platforms/samples")
        var checked = Set<Int>()
        for file in ["01-40","41-80","81-120","../PRODUCT_INPUTS"] {
            let input = try String(contentsOf:base.appendingPathComponent(file+".tsv"),encoding:.utf8)
            for row in input.split(whereSeparator:\.isNewline) {
                let fields = row.split(separator:"\t").map(String.init)
                let number = try XCTUnwrap(fields.first.flatMap(Int.init))
                XCTAssertEqual(fields.count,3)
                XCTAssertTrue(checked.insert(number).inserted)
                if fields[1] == "-" { XCTAssertTrue(all[number-1].shareOnly); continue }
                let address = try XCTUnwrap(Inbox.links("好文「"+fields[1]+"」，推荐").first)
                XCTAssertEqual(PlatformRegistry.match(URL(string:address))?.number,number,fields[1])
                XCTAssertFalse(fields[2].isEmpty)
            }
        }
        XCTAssertEqual(checked,Set(all.map(\.number)))
        for spec in all {
            if !spec.pathPattern.isEmpty { XCTAssertEqual(try NSRegularExpression(pattern:spec.pathPattern).numberOfCaptureGroups,1,spec.id) }
            for host in spec.domains + spec.shortcuts {
                XCTAssertEqual(site(host+"/example")?.id,spec.id,host)
                if !host.contains("/") { XCTAssertNil(site(host+".wrong.example/post"),host) }
            }
        }
        XCTAssertEqual(site("tv.sohu.com/v/a")?.name,"搜狐视频")
        XCTAssertEqual(site("www.sohu.com/a/a")?.name,"搜狐新闻")
        XCTAssertEqual(site("music.163.com/song?id=23")?.name,"网易云音乐")
        XCTAssertNil(site("google.com/maps-ad"))
        XCTAssertNil(site("fake.google.com/maps"))
        XCTAssertNil(site("b23.tv@evil.example"))
        XCTAssertNil(site("wrongbilibili.com/a"))
        XCTAssertNil(site("x.com:9001/jack/status/12"))
        XCTAssertEqual(Inbox.links("图文 (https://en.wikipedia.org/wiki/Swift_(programming_language))。"),["https://en.wikipedia.org/wiki/Swift_(programming_language)"])
    }

    func testKuaishouRedirectKeepsOnlyTheVerifiedWorkAndRejectsConflictingIDs() async throws {
        let entry = try XCTUnwrap(URL(string:"https://v.kuaishou.com/example"))
        let base = "https://v.m.chenzhongtech.com/fw/photo/3x1234567890abc"
        let url = try XCTUnwrap(URL(string:base + "?shareToken=example&photoId=3x1234567890abc#preview"))
        let route = PublicWeb.Route(start:entry,image:false)
        let accepted = await route.accepts(url)
        XCTAssertTrue(accepted)
        XCTAssertEqual(PageAdapter.pageRequest(url).absoluteString,base)
        let key = await route.id
        XCTAssertEqual(key,"3x1234567890abc")
        for bad in [base + "?photoId=other",base + "/extra",base + "?photoId=3x1234567890abc&photoId=other",
                    base.replacingOccurrences(of:"/photo/",with:"/profile/"),
                    base.replacingOccurrences(of:"v.m.",with:"other.v.m."),base+"2"] {
            let wrong = await route.accepts(try XCTUnwrap(URL(string:bad)))
            XCTAssertFalse(wrong,bad)
        }
        let publicShare = base.replacingOccurrences(of:"v.m.",with:"kphm5nf3.m.")
        let next = try XCTUnwrap(URL(string:publicShare + "?photoId=3x1234567890abc&shareToken=omit"))
        let nextRoute = PublicWeb.Route(start:entry,image:false)
        let followed = await nextRoute.accepts(next)
        XCTAssertTrue(followed)
        XCTAssertEqual(PageAdapter.pageRequest(next).absoluteString,publicShare)
        for wrong in [publicShare + "?photoId=456", publicShare + "X",
                      publicShare.replacingOccurrences(of:"kphm5nf3",with:"arbitrary"),
                      publicShare.replacingOccurrences(of:"/photo/",with:"/long-video/")] {
            let denied = await nextRoute.accepts(try XCTUnwrap(URL(string:wrong)))
            XCTAssertFalse(denied)
        }
        let other = try XCTUnwrap(URL(string:base.replacingOccurrences(of:"/photo/",with:"/long-video/")))
        XCTAssertEqual(PageAdapter.forURL(other).contentID(other),key)
        let errorPage = "<meta property='og:description' content='See other works'><div class=error-content>作品未找到</div>"
        let failed = try await PageAdapter.forURL(url).parse(html:errorPage,url:url,original:entry.absoluteString,mode:.none,limit:0)
        XCTAssertEqual(failed.bodyResult,.failed)
        XCTAssertTrue(failed.markdown.isEmpty)
        XCTAssertEqual(failed.canonical,base)
        XCTAssertTrue(RenderedPage.canOpen(failed))
        XCTAssertTrue(RenderedPage.matches(url,clip:failed))
        var spoof = failed
        spoof.canonical = base + "2"
        XCTAssertFalse(RenderedPage.canOpen(spoof))
    }

    func testAllTrailsWidgetCanResolveOnlyItsOwnTrailOnTheSameHost() throws {
        var clip = Clip()
        clip.platform = "AllTrails"
        clip.original = "https://www.alltrails.com/widget/trail/canada/british-columbia/dunn-peak?u=m"
        let link = "https://www.alltrails.com/trail/canada/british-columbia/dunn-peak"
        XCTAssertTrue(RenderedPage.matches(try XCTUnwrap(URL(string:link)),clip:clip))
        for other in [link + "-loop",link.replacingOccurrences(of:"www.",with:"other.")] {
            XCTAssertFalse(RenderedPage.matches(try XCTUnwrap(URL(string:other)),clip:clip))
        }
    }

    func testIDsRedirectsAndAddressBoundaries() async throws {
        func key(_ address:String) -> String? {
            let url = URL(string:"https://" + address)!
            return PageAdapter.forURL(url).contentID(url)
        }
        XCTAssertEqual(key("www.bilibili.com/video/BV1ta4y1i7KA/?spm_id_from=x"),"video/BV1ta4y1i7KA")
        XCTAssertEqual(key("www.threads.net/@user/post/xy12"),key("www.threads.com/@user/post/xy12"))
        XCTAssertEqual(key("redd.it/abc"),key("reddit.com/r/topic/comments/abc/title"))
        XCTAssertNotEqual(key("music.163.com/song?id=12"),key("music.163.com/album?id=12"))
        XCTAssertNotEqual(key("book.douban.com/subject/123/"),key("movie.douban.com/subject/123/"))
        XCTAssertNotEqual(key("mastodon.social/@user/42"),key("fosstodon.org/@user/42"))
        XCTAssertEqual(key("m.v.qq.com/x/m/play?vid=p3353dbvy6v&cid=&share_from=copy"),"p3353dbvy6v")
        XCTAssertNil(key("m.v.qq.com/x/m/play?vid=p3353dbvy6v&vid=p0026od7h45"))
        let oldNews = "new.qq.com/omn/20210625/20210625A02WJ800.html"
        XCTAssertEqual(key(oldNews),"20210625A02WJ800")
        XCTAssertNotEqual(key(oldNews),key("new.qq.com/omn/20210625/20210625A02WJ801.html"))
        XCTAssertNil(key("new.qq.com/omn/20210625/20210624A02WJ800.html"))
        XCTAssertNil(key("new.qq.com/omn/20210625"))
        let news = PublicWeb.Route(start:URL(string:"https://" + oldNews)!,image:false)
        let targetsStory = await news.accepts(URL(string:"https://new.qq.com/rain/a/20210625A02WJ800")!)
        XCTAssertTrue(targetsStory)
        XCTAssertNil(key("news.ycombinator.com/item?id=1&id=2"))
        XCTAssertNil(key("x.com/u/status/123abc"))
        XCTAssertNil(key("youtube.com/abcdefghijk"))
        XCTAssertEqual(key("m.miyoushe.com/ys/#/article/51181478"),key("www.miyoushe.com/ys/article/51181478"))
        XCTAssertNil(key("m.miyoushe.com/ys/#/article/51181478/replies"))
        for prefix in ["", "widget/", "explore/", "fr/"] {
            XCTAssertEqual(key("www.alltrails.com/" + prefix + "trail/us/colorado/burning-bear-trail/?u=i"),
                           "us/colorado/burning-bear-trail")
        }
        XCTAssertNil(key("www.alltrails.com/profile/private/trail/us/colorado/path"))
        let route = PublicWeb.Route(start:URL(string:"https://b23.tv/key")!,image:false)
        let ok = await route.accepts(URL(string:"https://www.bilibili.com/video/BV123")!)
        let replacement = await route.accepts(URL(string:"https://www.bilibili.com/video/BV124")!)
        let crossSite = await route.accepts(URL(string:"https://www.bilibili.com.other.com/video/BV123")!)
        XCTAssertTrue(ok)
        XCTAssertFalse(replacement || crossSite)
        for host in ["localhost","127.0.0.1","[::1]","192.168.0.1","metadata.internal","host.local","example.com:9999","user@github.com"] {
            XCTAssertFalse(PublicWeb.allowed(URL(string:"https://"+host)!))
        }
        for bytes:[UInt8] in [[127,0,0,1],[169,254,169,254],[10,2,3,4],[172,16,4,5],[100,68,0,1],[192,168,1,1],Array(repeating:0,count:16),[0,0,0,0,0,0,0,0,0,0,255,255,127,0,0,1]] {
            XCTAssertFalse(WebAccess.routable(bytes))
        }
        XCTAssertTrue(WebAccess.routable([93,184,216,34]))
    }

    func testShareOnlyAndUnavailableInput() async throws {
        struct NoWeb:WebClient {
            func get(_ url:URL,image:Bool) async throws -> Fetch {
                XCTFail("private link fetched")
                throw URLError(.badURL)
            }
        }
        let dir = fm.temporaryDirectory.at(UUID().uuidString)
        defer { try? fm.removeItem(at:dir) }
        let inbox = Inbox(root:dir), library = Library(inbox:inbox,web:NoWeb())
        for (id,address) in [("channels","channels.weixin.qq.com/test"),("qzone","user.qzone.qq.com/12"),("discord","discord.com/channels/123/456/7"),("telegram","t.me/c/123/444"),("snapchat","www.snapchat.com/add/xxx")] {
            let source = "https://" + address
            try inbox.enqueue("我的资料 " + source)
            let clip = try await library.prepare(inbox.list()[0])
            XCTAssertEqual(clip.platformID,id)
            XCTAssertEqual(clip.original,source)
            XCTAssertEqual(clip.bodyResult,.skipped)
            XCTAssertNotNil(clip.sharedText)
            try await library.save(clip)
        }
        try inbox.enqueue("【微信朋友圈】本人提供的说明 https://www.example.org/embedded")
        let manual = try await library.prepare(inbox.list()[0])
        XCTAssertEqual(manual.platformID,"moments")
        XCTAssertNil(manual.original)
        XCTAssertEqual(manual.provenance,"用户指定来源")
        let record = try await library.save(manual)
        let reopened = try BundleIO.check(library.saved(record.id))
        XCTAssertTrue(reopened.markdown.contains("本人提供"))
        XCTAssertEqual(reopened.category,"帖子")
    }

    func testOptInTextIsPortableWithoutFetchingEmbeddedURLs() async throws {
        struct NoNetwork:WebClient {
            func get(_ url:URL,image:Bool) async throws -> Fetch {
                XCTFail("Unexpected network request")
                throw URLError(.badURL)
            }
        }
        let root = fm.temporaryDirectory.at(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        let inbox = Inbox(root:root)
        let source = Library(inbox:inbox,web:NoNetwork())
        let destination = Library(inbox:Inbox(root:root.at("fresh")),web:NoNetwork())
        for site in PlatformRegistry.all where site.shareOnly {
            let text = "【\(site.name)】主动提供的测试文字 https://example.org/a"
            try inbox.enqueue(text)
            let clip = try await source.prepare(inbox.list()[0])
            XCTAssertEqual(clip.platformID,site.id)
            XCTAssertEqual(clip.markdown,text)
            XCTAssertTrue(clip.assets.isEmpty)
            let saved = try await source.save(clip)
            let file = try await source.export(saved,zipped:true)
            defer { try? fm.removeItem(at:file.deletingLastPathComponent()) }
            let restored = try await destination.restore(file)
            XCTAssertEqual(restored.platformID,site.id)
            XCTAssertEqual(restored.markdown,text)
            XCTAssertNil(restored.original)
        }
    }

    func testExtractionBoundaries() async throws {
        func parse(_ host:String,_ html:String) async throws -> Clip {
            let url = URL(string:"https://"+host)!
            return try await PageAdapter.forURL(url).parse(html:html,url:url,original:url.absoluteString,mode:.visible,limit:10)
        }
        let post = try await parse("mp.weixin.qq.com/s/abc","<div id=activity-name>文章</div><a id=js_name>甲</a><div id=js_content>第一<img data-src='/a.png'><div class=advertisement>广告</div>第二<img data-src='/b.png'></div>")
        let wrongPin = try await parse("www.pinterest.com/pin/123/", """
            <body><h1>误导内容</h1><link rel="canonical" href="https://www.pinterest.com/pin/456/">
            <meta property="og:image" content="https://example.org/b.jpg"></body>
            """)
        XCTAssertEqual(wrongPin.bodyResult,.failed)
        XCTAssertTrue(wrongPin.assets.isEmpty)
        XCTAssertEqual(wrongPin.canonical,wrongPin.original)
        XCTAssertEqual(post.author,"甲")
        XCTAssertEqual(post.assets.compactMap(\.source),["https://mp.weixin.qq.com/a.png","https://mp.weixin.qq.com/b.png"])
        XCTAssertFalse(post.markdown.contains("广告"))
        let video = try await parse("www.bilibili.com/video/BV123","<title>测试短片</title><meta name=twitter:image content=/p.png><div id=v_desc>说明</div>")
        XCTAssertEqual(video.markdown,"说明")
        XCTAssertEqual(video.assets.first(where:{ $0.role == .video })?.source,video.original)
        XCTAssertTrue(video.assets.allSatisfy{ $0.path == nil })
        let gate = try await parse("www.bilibili.com/video/BV123","<title>验证码_哔哩哔哩</title><article>验证码提示</article>")
        XCTAssertEqual(gate.bodyResult,.failed)
        XCTAssertTrue(gate.markdown.isEmpty)
        let mix = try await parse("www.threads.net/@aa/post/12","<meta name=twitter:description content=分享><article>推荐一</article><article>推荐二</article>")
        XCTAssertEqual(mix.markdown,"分享")
        XCTAssertEqual(mix.bodyResult,.partial)
        let raw = Data("<meta charset=gbk>".utf8) + Data([0xd6,0xd0,0xce,0xc4])
        XCTAssertEqual(WebAccess.decode(raw),"<meta charset=gbk>中文")
    }

    func testBoundVideoDataAndEmptyShell() async throws {
        let state = """
        <script>window.__INITIAL_STATE__={"videoData":{"bvid":"BV123","state":0,"title":"轨道",
        "desc":"科学短片","owner":{"mid":99,"name":"发布者"},"pubdate":1700000000}};(function(){})()</script>
        """
        func read(_ path:String, _ html:String) async throws -> Clip {
            let url = URL(string:"https://" + path)!
            return try await PageAdapter.forURL(url).parse(html:html,url:url,original:url.absoluteString,mode:.none,limit:0)
        }
        let post = try await read("www.bilibili.com/video/BV123/",state)
        XCTAssertEqual(post.markdown,"科学短片")
        XCTAssertEqual(post.profile,"https://space.bilibili.com/99")
        XCTAssertEqual(post.published?.timeIntervalSince1970,1700000000)
        for link in ["BV124","BV123?p=2"] {
            let other = try await read("www.bilibili.com/video/" + link,state)
            XCTAssertTrue(other.markdown.isEmpty)
            XCTAssertNil(other.author)
        }
        let shell = try await read("www.kuaishou.com/short-video/abc",
            "<title>短视频-快手</title><meta name=description content=快手是一款国民级短视频App><main>热门推荐</main>")
        XCTAssertEqual(shell.bodyResult,.failed)
        XCTAssertTrue(shell.markdown.isEmpty && shell.assets.isEmpty)
        let guide = try await read("baike.toutiao.com/detail/1/2/3",
            "<div class=xgbk-markdown-container-time>2025-02-19 17:14:35更新</div><div class=xgbk-markdown-body>指南</div>")
        XCTAssertNotNil(guide.modified)
        XCTAssertNil(guide.publishedText)
        XCTAssertEqual(guide.sourceKind,"文章")
    }

    func testOnlyPublicAlbumStaticImagesInOrder() async throws {
        let page = URL(string:"https://imgur.com/gallery/sample-a1")!
        let media = ["X","Y","Z"].map { key in
            ["id":key,"type":"image","mime_type":"image/jpeg","url":"https://i.imgur.com/\(key).jpg",
             "metadata":["description":"<img src='bad'> \(key)","is_animated":key == "Y","has_sound":false]] as JSON
        }
        func read(_ id:String,_ shared:Bool) async throws -> Clip {
            let data = try JSONSerialization.data(withJSONObject:["media":media,"id":id,"privacy":"public",
                "shared_with_community":shared,"is_mature":false,"is_ad":false,"title":"图集"] as JSON)
            let encoded = try JSONEncoder().encode(String(decoding:data,as:UTF8.self))
            let html = "<script>window.postDataJSON=" + String(decoding:encoded,as:UTF8.self) + "</script>"
            return try await PageAdapter.forURL(page).parse(html:html,url:page,original:page.absoluteString,mode:.none,limit:0)
        }
        let album = try await read("a1",true)
        XCTAssertEqual(album.assets.compactMap(\.source),["https://i.imgur.com/X.jpg","https://i.imgur.com/Z.jpg"])
        XCTAssertTrue(album.markdown.contains("&lt;img"))
        let unshared = try await read("a1",false)
        let other = try await read("a2",true)
        XCTAssertTrue(unshared.assets.isEmpty && other.assets.isEmpty)
    }

    func testEmbedAndJSONBoundaries() async throws {
        let source = URL(string:"https://vimeo.com/12345")!
        let data = Data(#"{"provider_name":"Vimeo","video_id":12345,"type":"video","title":"A & B","description":"Real summary","html":"<script>bad</script>","thumbnail_url":"https://cdn.example.org/a.jpg"}"#.utf8)
        let card = try XCTUnwrap(EmbedCard.decode(data,source:source))
        XCTAssertFalse(String(decoding:card.data,as:UTF8.self).contains("<script"))
        XCTAssertNil(EmbedCard.decode(data,source:URL(string:"https://vimeo.com/12346")!))
        XCTAssertNil(EmbedCard.request(for:URL(string:"https://vimeo.com/12345?h=unlisted")!))
        XCTAssertNil(EmbedCard.request(for:URL(string:"https://vimeo.com/12345/private")!))
        let tiktok = URL(string:"https://www.tiktok.com/@name/video/234")!
        let html = """
        <title>TikTok - Make Your Day</title><script id="__UNIVERSAL_DATA_FOR_REHYDRATION__" type="application/json">
        {"__DEFAULT_SCOPE__":{"webapp.video-detail":{"statusCode":0,"itemInfo":{"itemStruct":{"id":"234","desc":"First post","author":{"nickname":"Maker","uniqueId":"name"},"video":{"cover":"/c.jpg","playAddr":"/stream"},"secret":false,"privateItem":false,"forFriend":false,"isProhibited":false,"takeDown":0}}}}}
        </script>
        """
        func parsed(_ page:String) async throws -> Clip {
            try await PageAdapter.forURL(tiktok).parse(html:page,url:tiktok,original:tiktok.absoluteString,mode:.none,limit:0)
        }
        let video = try await parsed(html)
        XCTAssertEqual(video.markdown,"First post")
        XCTAssertEqual(video.author,"Maker")
        XCTAssertEqual(video.profile,"https://www.tiktok.com/@name")
        XCTAssertEqual(video.assets.compactMap(\.source),["https://www.tiktok.com/c.jpg",tiktok.absoluteString])
        for changed in [html.replacingOccurrences(of:"234",with:"235"),html.replacingOccurrences(of:"false",with:"true")] {
            let result = try await parsed(changed)
            XCTAssertTrue(result.markdown.isEmpty && result.assets.isEmpty)
        }
    }

    func testLoadedPostSelectionAndGates() async throws {
        func capture(_ link:String, _ html:String) async throws -> Clip {
            let url = URL(string:"https://" + link)!
            return try await PageAdapter.forURL(url).parse(html:html,url:url,original:url.absoluteString,mode:.none,limit:0)
        }
        let reddit = """
        <shreddit-post id="t3_wrong" author="Other"><div slot="text-body">Unrelated</div></shreddit-post>
        <shreddit-post id="t3_abc" author="Green" post-title="Nature" created-timestamp="2025-01-01T12:12:12Z">
        <div slot="text-body">Tree</div></shreddit-post>
        """
        let post = try await capture("www.reddit.com/r/news/comments/abc/story/",reddit)
        XCTAssertEqual(post.markdown,"Tree")
        XCTAssertEqual(post.author,"Green")
        XCTAssertEqual(post.title,"Nature")
        XCTAssertNotNil(post.published)
        let miss = try await capture("www.reddit.com/r/news/comments/abd/story/",reddit)
        XCTAssertEqual(miss.bodyResult,.failed)
        let cards = """
        <div class=card-wrap mid=200><a class=name>其他</a><div class=weibo-text>推荐</div></div>
        <div class=card-wrap mid=201><a class=name>作者</a><div class=weibo-text>原帖</div></div>
        """
        let status = try await capture("m.weibo.cn/detail/201",cards)
        XCTAssertEqual(status.markdown,"原帖")
        XCTAssertEqual(status.author,"作者")
        let denied = try await capture("mp.weixin.qq.com/mp/wappoc_appmsgcaptcha","<div id=js_content>请验证</div>")
        XCTAssertEqual(denied.bodyResult,.failed)
        let link = "mp.weixin.qq.com/s?__biz=ABCDEF%3D%3D&mid=10&idx=2&sn=ignored"
        let article = try await capture(link,"<div id=js_content>内容</div><span id=publish_time>2025-03-01 10:46</span>")
        XCTAssertEqual(article.sourceID,"article/ABCDEF==/10/2")
        XCTAssertNotNil(article.published)
        let bad = try await capture(link+"&idx=3","<div id=js_content>内容</div>")
        XCTAssertNil(bad.sourceID)
        let tieba = try await capture("tieba.baidu.com/p/123","<h1 class=core_title_txt>楼主</h1><div class=d_post_content>首帖</div><div class=d_post_content>回复</div>")
        XCTAssertEqual(tieba.title,"楼主")
        XCTAssertEqual(tieba.markdown,"首帖")
        let video = try await capture("www.kuaishou.com/short-video/abc","<div class=video-detail><span class=user-name>甲</span><div class=video-desc>说明</div></div>")
        XCTAssertEqual(video.markdown,"说明")
        XCTAssertEqual(video.author,"甲")
    }

    func testLoadedArticleTimesAndPodcasts() async throws {
        func parse(_ location:String, _ html:String) async throws -> Clip {
            let url = URL(string:"https://" + location)!
            return try await PageAdapter.forURL(url).parse(html:html,url:url,original:url.absoluteString,mode:.none,limit:0)
        }
        let post = try await parse("www.miyoushe.com/ys/article/123","""
        <div class=mhy-article-page-updatetime><span>文章发表：2024-12-18</span><span>最后编辑：2025-01-08</span></div>
        <div class=mhy-article-page__content>其他<div class=mhy-img-text-article__content>目标</div></div>
        <span class=mhy-account-title__name>评论者</span>
        <a class=mhy-user-card__link href="/ys/user?id=2"><span class=mhy-account-title__name>发布者</span></a>
        """)
        XCTAssertEqual(post.author,"发布者")
        XCTAssertEqual(post.publishedText,"2024-12-18")
        XCTAssertEqual(post.modifiedText,"最后编辑：2025-01-08")
        XCTAssertEqual(post.markdown,"目标")
        let audio = try await parse("www.ximalaya.com/sound/123","""
        <div class=sound-detail><h1 class=title-wrapper>专题</h1><div class=category><span class=time>2020-02-10 12:08:30</span></div>
        <div class=sound-intro>声音简介<article class=intro>这一集</article></div></div>
        """)
        XCTAssertEqual(audio.title,"专题")
        XCTAssertNotNil(audio.published)
        XCTAssertEqual(audio.markdown,"这一集")
    }

    func testIncompleteCardsUseOnlyRelevantStructuredFacts() async throws {
        func parse(_ link:String,_ record:String) async throws -> Clip {
            let url = URL(string:"https://" + link)!
            let page = "<title>Item</title><script type='application/ld+json'>" + record + "</script>"
            return try await PageAdapter.forURL(url).parse(html:page,url:url,original:url.absoluteString,mode:.none,limit:0)
        }
        let product = try await parse("www.etsy.com/listing/123/item",#"[{"@type":"Product","url":"/listing/124/other","description":"Other product"},{"@type":"Product","url":"/listing/123/item","brand":{"name":"Example"},"offers":{"price":"10.50","priceCurrency":"USD"}}]"#)
        XCTAssertEqual(product.bodyResult,.partial)
        XCTAssertTrue(product.markdown.contains("10.50 USD"))
        XCTAssertFalse(product.markdown.contains("Other product"))
        let store = try await parse("www.yelp.com/biz/sample",#"{"@type":"LocalBusiness","address":{"streetAddress":"Main St","addressLocality":"Berlin"}}"#)
        XCTAssertEqual(store.markdown,"地址 · Main St, Berlin")
        let movie = try await parse("www.imdb.com/title/tt1234/",#"{"@type":"Movie","director":[{"name":"Leslie"}],"duration":"PT2H"}"#)
        XCTAssertTrue(movie.markdown.contains("导演 · Leslie"))
        let album = try await parse("y.qq.com/n/ryqq/albumDetail/abc",#"{"@type":"MusicAlbum","byArtist":{"name":"Example"},"track":{"url":"https://test.invalid/music"}}"#)
        XCTAssertEqual(album.markdown,"艺人 · Example")
        XCTAssertTrue(album.assets.isEmpty)
    }

    func testMapShareLabelsAreNotPlaceIdentities() {
        let path = "https://www.google.com/maps/"
        func label(_ value:String) -> String? { PageAdapter.mapLabel(URL(string:path + value)!) }
        XCTAssertEqual(label("place/Eiffel+Tower/@48,2,16z"),"Eiffel Tower")
        XCTAssertEqual(label("search/?api=1&query=A%2BB+Cafe"),"A+B Cafe")
        XCTAssertNil(label("search/?api=1&query=A&query=B"))
        XCTAssertNil(label("place/@48,2,16z"))
        XCTAssertNil(label("place/invalid%0Alabel"))
        let link = URL(string:path + "search/?api=1&query=Park")!
        XCTAssertNil(PageAdapter.forURL(link).contentID(link))
    }

    func testOfficialPostCardsRequireMatchingSourceAndDropEmbedScripts() async throws {
        func parse(_ data:Data, _ source:URL) async throws -> Clip {
            let result = try XCTUnwrap(EmbedCard.decode(data,source:source))
            let html = String(decoding:result.data,as:UTF8.self)
            XCTAssertFalse(html.contains("<script") || html.contains("anything()"))
            return try await PageAdapter.forURL(source).parse(html:html,url:source,original:source.absoluteString,mode:.none,limit:0)
        }
        let tweet = URL(string:"https://x.com/Test/status/123")!
        let x = Data(#"{"provider_name":"X","type":"rich","url":"https://x.com/Test/status/123","author_name":"Example","author_url":"https://x.com/Test","html":"<blockquote class=twitter-tweet><p>Stars &amp; lights</p><a href='https://x.com/Test/status/123'>May 5, 2014</a></blockquote><script>anything()</script>"}"#.utf8)
        let post = try await parse(x,tweet)
        XCTAssertEqual(post.publishedText,"May 5, 2014")
        XCTAssertEqual(post.markdown,"Stars & lights")
        XCTAssertNil(EmbedCard.decode(x,source:URL(string:"https://x.com/Other/status/123")!))
        let reddit = URL(string:"https://www.reddit.com/r/test/comments/ab12")!
        let r = Data(#"{"provider_name":"reddit","type":"rich","title":"Scope","author_name":"Maker","html":"<blockquote class=reddit-embed-bq><a href='https://www.reddit.com/r/test/comments/ab12/scope/'>Scope</a></blockquote>"}"#.utf8)
        let card = try await parse(r,reddit)
        XCTAssertEqual(card.bodyResult,.partial)
        XCTAssertEqual(card.markdown,"r/test")
        let stub = String(decoding:r,as:UTF8.self)
        for (host, valid) in [("www.reddit.com",true),("www.reddit.com.example.org",false)] {
            let author = "<a href='https://\(host)/user/Maker/'>u/Maker</a>"
            let data = Data(stub.replacingOccurrences(of:"</blockquote>",with:author + "</blockquote>").utf8)
            let linked = try await parse(data,reddit)
            XCTAssertEqual(linked.profile,valid ? "https://www.reddit.com/user/Maker/" : nil)
            XCTAssertEqual(linked.handle,valid ? "Maker" : nil)
            XCTAssertEqual(linked.markdown,"r/test")
        }
        XCTAssertNil(EmbedCard.decode(r,source:URL(string:"https://www.reddit.com/r/other/comments/ab12")!))
        XCTAssertTrue(EmbedCard.emptyDiscussion(Data("<title>Reddit</title><body><script>boot()</script></body>".utf8)))
        for html in ["<form hidden></form>","<article>content</article>","<p>Login</p>"] {
            XCTAssertFalse(EmbedCard.emptyDiscussion(Data(("<title>Reddit</title>" + html).utf8)))
        }
        for (base,suffix) in [(tweet,"?s=46&t=private"),(reddit,"?utm_medium=web3x&utm_source=share")] {
            let tracking = try XCTUnwrap(URL(string:base.absoluteString + suffix))
            let endpoint = try XCTUnwrap(EmbedCard.request(for:tracking))
            XCTAssertEqual(endpoint,EmbedCard.request(for:base))
            XCTAssertFalse(endpoint.absoluteString.contains("private"))
        }
        for address in ["x.com/user/status/123?t=private&key=secret","x.com/user/status/123/photo/1",
                        "www.reddit.com/r/test/comments/ab12/name/abc","stackoverflow.com/questions/7/title#8"] {
            XCTAssertNil(EmbedCard.request(for:URL(string:"https://" + address)!))
        }
    }

    func testQuestionAttributionAndBudget() async throws {
        let source = URL(string:"https://stackoverflow.com/questions/345/what")!
        let data = Data(#"{"items":[{"question_id":345,"title":"A &amp; B","link":"https://stackoverflow.com/questions/345/what","owner":{"display_name":"Coder","link":"https://stackoverflow.com/users/12/test"},"body":"<pre><code>print(1)</code></pre><script>bad()</script>","content_license":"CC BY-SA 4.0","creation_date":1700000000}],"backoff":120}"#.utf8)
        let result = try XCTUnwrap(EmbedCard.decode(data,source:source))
        let html = String(decoding:result.data,as:UTF8.self)
        XCTAssertFalse(html.contains("bad()"))
        let clip = try await PageAdapter.forURL(source).parse(html:html,url:source,original:source.absoluteString,mode:.none,limit:0)
        XCTAssertEqual(clip.title,"A & B")
        XCTAssertEqual(clip.author,"Coder")
        XCTAssertTrue(clip.markdown.contains("print(1)") && clip.markdown.contains("CC BY-SA 4.0"))
        XCTAssertNil(EmbedCard.decode(data,source:URL(string:"https://stackoverflow.com/q/346")!))
        let budget = QuestionBudget(), now = Date()
        let allowed = await budget.begin("345",now:now)
        let concurrent = await budget.begin("346",now:now)
        await budget.finish(data,now:now)
        let backoff = await budget.begin("346",now:now.addingTimeInterval(119))
        let resumed = await budget.begin("346",now:now.addingTimeInterval(121))
        await budget.finish(Data("{}".utf8),now:now.addingTimeInterval(121))
        let repeatRequest = await budget.begin("346",now:now.addingTimeInterval(150))
        XCTAssertEqual([allowed,concurrent,backoff,resumed,repeatRequest],[true,false,false,true,false])
    }

    func testSuppliedHTMLIsScopedAndDoesNotRequestPrivateImages() async throws {
        struct NoWeb:WebClient {
            func get(_ url:URL,image:Bool) async throws -> Fetch {
                XCTFail("No request is expected for private supplied HTML")
                throw URLError(.badURL)
            }
        }
        let dir = fm.temporaryDirectory.at(UUID().uuidString)
        defer { try? fm.removeItem(at:dir) }
        let inbox = Inbox(root:dir), library = Library(inbox:inbox,web:NoWeb())
        let input = try inbox.start()
        let first = "https://discord.com/channels/123/456/789"
        let doc = "<link rel=canonical href='\(first)'><div id='message-content-789'>本人提供<img src='https://example.org/test.jpg'></div>"
        let sibling = "<div id=message-content-788>其他消息<img src='/other.png'></div>"
        XCTAssertThrowsError(try PageAdapter.importedPostURL(sibling + doc))
        input.input.html = doc.replacingOccurrences(of:"<div",with:sibling + "<div")
        try input.commit()
        let clip = try await library.prepare(input.input)
        XCTAssertEqual(clip.original,first)
        XCTAssertFalse(clip.markdown.contains("其他消息"))
        XCTAssertEqual(clip.pictures.count,1)
        XCTAssertEqual(clip.platformID,"discord")
        XCTAssertTrue(clip.markdown.contains("本人提供"))
        XCTAssertEqual(clip.pictures.first?.result,.skipped)
        let another = "<meta property='og:url' content='https://discord.com/channels/123/456/790'>"
        XCTAssertThrowsError(try PageAdapter.importedPostURL(another+doc))
        let url = URL(string:"https://medium.com/news/story-ab1234567890")!
        let paywall = """
        <script type="application/ld+json">{"@type":"Article","articleBody":"不应写入","isAccessibleForFree":false}</script>
        <article>请订阅</article>
        """
        let denied = try await PageAdapter.forURL(url).parse(html:paywall,url:url,original:url.absoluteString,mode:.none,limit:0)
        XCTAssertEqual(denied.bodyResult,.failed)
        XCTAssertTrue(denied.markdown.isEmpty)
        let video = URL(string:"https://v.youku.com/v_show/id_XAB.html")!
        let card = "<meta property='og:title' content='公开片名'><meta property='og:description' content='公开简介'>"
        let limited = try await PageAdapter.forURL(video).parse(html:card+paywall,url:video,original:video.absoluteString,mode:.visible,limit:10)
        XCTAssertEqual(limited.markdown,"公开简介")
        XCTAssertEqual(limited.bodyResult,.partial)
        XCTAssertEqual(limited.assets.compactMap(\.source),[video.absoluteString])
        let redirects = PublicWeb.Route(start:URL(string:"https://t.cn/example")!,image:false)
        let arrived = await redirects.accepts(URL(string:"https://m.weibo.cn/detail/123")!)
        let unrelated = await redirects.accepts(URL(string:"https://github.com/org/repo")!)
        XCTAssertTrue(arrived)
        XCTAssertFalse(unrelated)
    }
}
