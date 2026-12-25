import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import ClipCore

final class RotationTests: XCTestCase {
    private func parse(_ address:String,_ html:String) async throws -> Clip {
        let source = try XCTUnwrap(URL(string:"https://" + address))
        return try await PageAdapter.forURL(source).parse(html:html,url:source,original:source.absoluteString,mode:.none,limit:0)
    }

    func testTraktMovieAndEpisodeScope() async throws {
        let base = "trakt.tv/shows/example"
        let episode = base + "/seasons/2/episodes/1"
        let html = """
        <meta property="og:url" content="https://\(episode)"><title>One</title>
        <div id="overview" class="info"><ul class="additional-stats">
        <li><label>Runtime</label>42 mins<meta itemprop="duration" content="P42M"></li>
        <li><label>Director</label><a href="/people/person">Person</a></li>
        <li><label>Genres</label><span itemprop="genre">Drama</span></li></ul>
        <div id="overview" itemprop="description">A visitor discovers the waiting room is empty.</div></div>
        <aside><ul class="additional-stats"><li><label>Runtime</label>80 mins</li></ul></aside>
        """
        let item = try await parse(episode,html)
        XCTAssertEqual(item.sourceID,"shows/example/seasons/2/episodes/1")
        XCTAssertEqual(item.sourceDetails,"导演 Person · 片长 42 mins · 类型 Drama")
        XCTAssertNil(item.author)
        let show = try await parse(base,html)
        XCTAssertEqual(show.bodyResult,.failed)
        XCTAssertNil(show.sourceDetails)
        let discussion = try await parse(episode + "/comments",html)
        XCTAssertNil(discussion.sourceID)
        let hidden = try await parse(episode,html.replacingOccurrences(of:"<li>",with:"<li hidden>"))
        XCTAssertNil(hidden.sourceDetails)
    }

    func testTraktChangelogIsolatedFromFilmsAndIndex() async throws {
        let path = "roadmap.trakt.tv/changelog/watch-list"
        let html = """
        <link rel=canonical href="https://\(path)"><meta property="og:title" content="Release notes">
        <meta name=author content="Trakt"><main><article class=pt-entry-page data-pt-id=abc data-pt-entry-page=abc>
        <div class=pt-entry-main><div class=pt-entry-meta><time datetime="2026-08-04T15:01:22.004Z"></time></div>
        <h1 class=pt-entry-title>Release notes</h1><div class=pt-entry-body>
        <p>Follow a new series.</p><img src="https://example.org/demo.jpg">
        <div class=pt-reactions>Sign in to vote</div></div></div></article><article>Next article</article></main>
        """
        let article = try await parse(path,html)
        XCTAssertEqual(article.category,"文章")
        XCTAssertEqual(article.sourceID,"changelog/watch-list")
        XCTAssertNotNil(article.published)
        XCTAssertTrue(article.markdown.contains("new series"))
        XCTAssertFalse(article.markdown.contains("Sign in") || article.markdown.contains("Next article"))
        XCTAssertEqual(article.pictures.map(\.role),[.image])
        let index = try await parse("roadmap.trakt.tv/changelog",html)
        let switched = try await parse(path+"-other",html)
        let unrelated = try await parse(path,html.replacingOccurrences(of:"data-pt-id=abc",with:"data-pt-id=def"))
        for clip in [index, switched, unrelated] {
            XCTAssertEqual(clip.bodyResult,.failed)
            XCTAssertTrue(clip.markdown.isEmpty)
        }
    }

    func testWikiIdentityAndPageLicenseStayWithTheArticle() async throws {
        let path = "en.wikipedia.org/wiki/Example"
        let html = """
        <link rel=canonical href="https://\(path)"><title>Example - Wikipedia</title>
        <link rel=license href="https://creativecommons.org/licenses/by-sa/4.0/deed.en">
        <h1 id=firstHeading>Example</h1><div id=mw-content-text><div class=mw-parser-output>
        <p>One original paragraph in an encyclopedia article.</p></div></div>
        """
        let page = try await parse(path,html)
        XCTAssertEqual(page.title,"Example")
        XCTAssertTrue(page.matches("CC BY-SA 4.0"))
        let invalid = try await parse(path,html.replacingOccurrences(of:"creativecommons.org",with:"creativecommons.org.example"))
        XCTAssertNil(invalid.sourceDetails)
        let wrong = try await parse("fr.wikipedia.org/wiki/Example",html)
        let missing = try await parse(path,html+"<div id=noarticletext>Not created</div>")
        XCTAssertEqual(wrong.bodyResult,.failed)
        XCTAssertEqual(missing.bodyResult,.failed)
    }

    func testPageDetailsAreScopedToUniqueMerchantOrItem() async throws {
        let product = "www.ebay.com/itm/12345"
        let html = """
        <link rel=canonical href="https://\(product)"><meta property="og:description" content="Original">
        <div id=descItemNumber>12345</div>
        <div id=mainContent><div id=vi-mskumap-none><span id=prcIsum itemprop=price content="24.50">24.50</span>
        <span itemprop=priceCurrency content="EUR"></span></div></div>
        <aside><span itemprop=price content="888">Other listing</span></aside>
        """
        let original = try await parse(product,html)
        XCTAssertEqual(original.sourceDetails,"页面标价 24.50 EUR")
        XCTAssertTrue(original.matches("24.50"))
        XCTAssertFalse(original.matches("888"))
        let current = try XCTUnwrap(URL(string:"https://" + product))
        let old = try XCTUnwrap(URL(string:"http://" + product))
        XCTAssertFalse(RenderedPage.matches(old,clip:original))
        XCTAssertTrue(RenderedPage.matchesDeclaration(old,page:current,clip:original))
        for value in ["http://www.ebay.com/itm/54321","http://www.ebay.com/itm/12345?other=1",
                      "http://www.ebay.com:80/itm/12345","http://www.ebay.com/itm/other/12345"] {
            let declared = try XCTUnwrap(URL(string:value))
            XCTAssertFalse(RenderedPage.matchesDeclaration(declared,page:current,clip:original))
        }
        let switched = try await parse("www.ebay.com/itm/56789",html)
        XCTAssertEqual(switched.bodyResult,.failed)
        let other = try await parse(product,html.replacingOccurrences(of:">12345<",with:">56789<"))
        XCTAssertNil(other.sourceDetails)
        let specs = """
        <div id=vi-desc-maincntr><section class=itemAttr><span itemprop=brand>
        <span itemprop=name>Items Co</span></span><span itemprop=mpn>AA-12</span></section></div>
        <section class=itemAttr><span itemprop=mpn>Wrong item</span></section>
        """
        let exact = try await parse(product,html+specs)
        XCTAssertEqual(exact.sourceDetails,"页面标价 24.50 EUR · 品牌 Items Co · 制造商零件号 AA-12")
        let repeated = try await parse(product,html+specs+specs)
        XCTAssertEqual(repeated.sourceDetails,original.sourceDetails)
        let merchant = "www.yelp.com/biz/store"
        let wrong = try await parse(merchant,"""
        <meta property="og:url" content="https://www.yelp.com/biz/other">
        <div class=map-box-address><address>Wrong address</address></div>
        """)
        XCTAssertEqual(wrong.bodyResult,.failed)
        XCTAssertTrue(wrong.markdown.isEmpty)
    }

    func testPublicGameShareBindsScreenshotsAndExcludesPlayer() async throws {
        let path = "api.xiaoheihe.cn/game/get_game_detail_share/?steam_appid=321"
        let html = """
        <title>Sample game</title>
        <link href="/static/game/game_detail_share/css/game-detail.css?v=2">
        <script>window.location = '/open_inapp/#heybox://opengame?appid=321&game_type=pc'</script>
        <div class=game-infomation><div class=cn-name>Sample game</div></div>
        <div class=game-intro><div class=game-intro-title>游戏简介</div>
        <div class=game-intro-content><div class=pub>Download now</div>A brief overview</div></div>
        <div class=video-list-wrapper><div class=video-list><div class=video-item-wrapper>
        <img src="https://media.st.dl.eccdnx.com/steam/apps/123/movie.jpg">
        <img src="https://media.st.dl.eccdnx.com/steam/apps/321/ss_one.jpg">
        <img src="https://media.st.dl.eccdnx.com/steam/apps/321/ss_two.jpg">
        <video src="https://example.org/unrelated.mp4"></video></div></div></div>
        """
        XCTAssertEqual(try PageAdapter.importedPostURL(html)?.absoluteString,"https://" + path)
        let post = try await parse(path,html)
        XCTAssertEqual(post.sourceID,"game/321")
        XCTAssertEqual(post.category,"游戏")
        XCTAssertEqual(post.markdown,"A brief overview")
        XCTAssertEqual(post.bodyResult,.partial)
        XCTAssertEqual(post.assets.map(\.role),[.image,.image])
        XCTAssertTrue(post.assets.first?.source?.hasSuffix("ss_one.jpg") == true)
        let wrong = try await parse(path,html.replacingOccurrences(of:"321/ss_two",with:"456/ss_two"))
        let conflict = try await parse(path + "&steam_appid=321",html)
        let restricted = try await parse(path,html + "<div class=login-required>Login</div>")
        for page in [wrong,conflict,restricted] {
            XCTAssertEqual(page.bodyResult,.failed)
            XCTAssertTrue(page.assets.isEmpty && page.markdown.isEmpty)
        }
    }

    func testVimeoPublicShareProtectsHiddenIDsAndSeparatesUploadTime() async throws {
        let link = URL(string:"https://vimeo.com/12345")!
        let player = URL(string:"https://player.vimeo.com/video/12345")!
        let endpoint = try XCTUnwrap(EmbedCard.request(for:link))
        XCTAssertEqual(EmbedCard.request(for:player),endpoint)
        XCTAssertEqual(EmbedCard.request(for:URL(string:link.absoluteString + "?share=copy")!),endpoint)
        for value in ["12345/private","12345?share=copy&h=secret","12345?share=secret","12345#private"] {
            XCTAssertNil(EmbedCard.request(for:URL(string:"https://vimeo.com/" + value)!))
        }
        XCTAssertNil(EmbedCard.request(for:URL(string:player.absoluteString + "?h=private")!))
        let json = """
        {"provider_name":"Vimeo","type":"video","video_id":12345,"uri":"/videos/12345",
         "title":"Tutorial","description":"One scene","author_name":"Studio","author_url":"https://vimeo.com/studio",
         "upload_date":"2020-03-01 09:05:06","thumbnail_url":"https://i.vimeocdn.com/video/a.jpg","html":"<iframe></iframe>"}
        """
        let page = try XCTUnwrap(EmbedCard.decode(Data(json.utf8),source:player))
        let post = try await parse("player.vimeo.com/video/12345",String(decoding:page.data,as:UTF8.self))
        XCTAssertEqual(post.markdown,"One scene")
        XCTAssertEqual(post.uploadedText,"2020-03-01 09:05:06")
        XCTAssertNil(post.published)
        XCTAssertEqual(post.handle,"studio")
        XCTAssertEqual(post.pictures.map(\.role),[.thumbnail])
        let other = json.replacingOccurrences(of:"/videos/12345",with:"/videos/321")
        XCTAssertNil(EmbedCard.decode(Data(other.utf8),source:link))
        let malformed = json.replacingOccurrences(of:"vimeo.com/studio",with:"vimeo.com.example.org/studio")
            .replacingOccurrences(of:"2020-03-01",with:"2020-02-31")
        let invalid = try XCTUnwrap(EmbedCard.decode(Data(malformed.utf8),source:link))
        let checked = try await parse("vimeo.com/12345",String(decoding:invalid.data,as:UTF8.self))
        XCTAssertNil(checked.profile)
        XCTAssertNil(checked.uploadedText)
    }

    func testTopicUsesBoundPublicTextAndKeepsRepliesSeparate() async throws {
        let path = "community.ebay.com/forum/selling-12/topic/delivery-345/"
        let html = """
        <body><link rel=canonical href="https://\(path)"><meta property="og:url" content="https://\(path)">
        <meta name=author content="Community"><article>Other listing</article>
        <script type="application/ld+json">
        {"@type":"DiscussionForumPosting","url":"https://\(path)","headline":"Delivery","text":"Combine parcels?",
        "author":{"name":"Seller"},"datePublished":"2026-02-03T02:01:00Z"}
        </script></body>
        """
        XCTAssertEqual(try PageAdapter.importedPostURL(html)?.host,"community.ebay.com")
        let post = try await parse(path,html)
        XCTAssertEqual(post.sourceID,"topic/345")
        XCTAssertEqual(post.category,"讨论")
        XCTAssertEqual(post.title,"Delivery")
        XCTAssertEqual(post.author,"Seller")
        XCTAssertEqual(post.markdown,"Combine parcels?")
        let other = try await parse(path.replacingOccurrences(of:"345",with:"456"),html)
        XCTAssertEqual(other.bodyResult,.failed)
        let conflict = try await parse(path,html.replacingOccurrences(of:"</body>",with:"<link rel=canonical href='https://www.ebay.com/itm/345'></body>"))
        XCTAssertTrue(conflict.markdown.isEmpty)
    }

    func testGuideExcludesRelatedListingAndShareImages() async throws {
        let path = "blog.yelp.com/community/local-shops/"
        let html = """
        <link rel=canonical href="https://\(path)"><main><header class=c-subheader-post>
        <h1 class=c-subheader-post__title>Local shops</h1><div class=c-subheader-post__authors>
        <a href="https://blog.yelp.com/author/ada/">Ada</a><img src="/share.png"></div></header>
        <article class=item-single><div class=item-single__content><p>Explore this area</p>
        <img src="/places.png"></div></article><article>Recommended shop</article></main>
        """
        let post = try await parse(path,html)
        XCTAssertEqual(post.sourceID,"blog/community/local-shops")
        XCTAssertEqual(post.category,"文章")
        XCTAssertEqual(post.author,"Ada")
        XCTAssertEqual(post.assets.map(\.source),["https://blog.yelp.com/places.png"])
        XCTAssertFalse(post.markdown.contains("Recommended"))
        let other = try await parse("blog.yelp.com/community/another/",html)
        XCTAssertEqual(other.bodyResult,.failed)
    }

    func testTargetAnswerExcludesToggleAndNeighbouringText() async throws {
        let url = "zhidao.baidu.com/question/123/answer/456.html"
        let html = """
        <div id=wgt-ask><h1><span class=ask-title>Which answer?</span></h1></div>
        <div id=target-content-456><div class=wgt-target-mask>展开全部</div>
        <div class=rich-content-container><p>Selected answer</p></div><p>Neighbour</p></div>
        <div id=target-content-789>Other answer</div>
        """
        let result = try await parse(url,html)
        XCTAssertEqual(result.title,"Which answer?")
        XCTAssertEqual(result.markdown,"Selected answer")
        let duplicate = try await parse(url,html+html)
        XCTAssertEqual(duplicate.bodyResult,.failed)
    }

    func testCodePenAlternateCannotChangeTheOwnerOrForwardAQuery() async throws {
        let url = "codepen.io/artist/details/abc"
        let html = """
        <meta property="og:description" content="A new layout">
        <link rel="alternate" type="application/json+oembed"
        href="https://codepen.io/api/oembed?url=https%3A%2F%2Fcodepen.io%2Fartist%2Fpen%2Fabc&amp;format=json">
        """
        let card = try await parse(url,html)
        XCTAssertEqual(card.canonical,"https://codepen.io/artist/pen/abc")
        XCTAssertEqual(card.original,"https://" + url)
        for changed in [html.replacingOccurrences(of:"artist",with:"other"),
                        html.replacingOccurrences(of:"abc",with:"abc%3Ftoken%3Dtest"),html+html] {
            let other = try await parse(url,changed)
            XCTAssertEqual(other.canonical,other.original)
        }
    }

    func testQuestionSeparatesAcceptedTextAndReplyCards() async throws {
        let page = "zhidao.baidu.com/question/345.html"
        let replies = "<div class='line content'>Unrelated reply</div>"
        let html = replies + "<div class=best-text>Selected answer</div>" + replies
        let post = try await parse(page,html)
        XCTAssertEqual(post.markdown,"Selected answer")
        let missing = try await parse(page,replies)
        XCTAssertFalse(missing.markdown.contains("Unrelated reply"))
    }

    func testPenEditorRequiresMatchingOwnerAndThumbnailID() async throws {
        let path = "codepen.io/editor/ada/pen/abc"
        let html = """
        <meta property="og:url" content="https://\(path)">
        <meta property="og:title" content="Tools"><meta property="og:description" content="Layout demo">
        <meta property="og:image" content="https://shots.codepen.io/ada/pen/different-800.jpg">
        <article>Rendered output</article>
        """
        let card = try await parse(path,html)
        XCTAssertEqual(card.handle,"ada")
        XCTAssertEqual(card.markdown,"Layout demo")
        XCTAssertTrue(card.assets.isEmpty)
        let other = try await parse("codepen.io/guest/pen/abc",html)
        XCTAssertEqual(other.bodyResult,.failed)
        XCTAssertTrue(RenderedPage.matches(URL(string:"https://codepen.io/ada/details/abc")!,clip:card))
        XCTAssertFalse(RenderedPage.matches(URL(string:"https://codepen.io/guest/pen/abc")!,clip:card))
        XCTAssertFalse(RenderedPage.matches(URL(string:"https://codepen.io/ada/pen/abc?token=test")!,clip:card))
    }

    func testShotUsesDesignProfileInsteadOfSocialHandle() async throws {
        let path = "dribbble.com/shots/55"
        let html = """
        <meta name="twitter:creator" content="@Social"><meta name="twitter:data1" content="@studio">
        <div class=shot-content><div class=user-details-section><a class=user-name href="/studio">Studio team</a></div>
        <div class=shot-page-container>Notes</div></div>
        """
        let post = try await parse(path,html)
        XCTAssertEqual(post.author,"Studio team")
        XCTAssertEqual(post.profile,"https://dribbble.com/studio")
        XCTAssertTrue(RenderedPage.matches(URL(string:"https://dribbble.com/shots/55-Layout")!,clip:post))
        XCTAssertFalse(RenderedPage.matches(URL(string:"https://dribbble.com/shots/56-Layout")!,clip:post))
    }

    func testSavedProjectSeparatesDisplayCandidatesAndOwnerFromPublisher() async throws {
        let address = "www.behance.net/gallery/42/Design"
        let credit = """
        <div class="project-owner-info single-owner-info"><div class=profile-list-name>
        <a href="https://www.behance.net/creator">Studio</a></div></div>
        """
        let page = """
        <meta name=author content=Behance><meta property='og:description' content='Concept notes'>
        <div class=project-published><span class=js-format-timestamp data-timestamp=1454371200>Feb 2, 2016</span></div>
        <div id=project-modules><img src="./My%20project_files/image.jpg"
        srcset="https://example.org/bad.jpg 300w, https://mir-s3-cdn-cf.behance.net/project_modules/disp/one.jpg 600w">
        <img src="backup_files/two.jpg"><p>Second module</p></div>
        """
        let saved = try await parse(address,credit + credit + page)
        XCTAssertEqual(saved.author,"Studio")
        XCTAssertEqual(saved.handle,"creator")
        XCTAssertEqual(saved.published?.timeIntervalSince1970,1454371200)
        XCTAssertTrue(saved.markdown.hasPrefix("Concept notes"))
        XCTAssertTrue(saved.markdown.contains("Second module"))
        XCTAssertEqual(saved.pictures.compactMap(\.source),["https://mir-s3-cdn-cf.behance.net/project_modules/disp/one.jpg"])
        let uncertain = try await parse(address,page + credit + credit.replacingOccurrences(of:"creator",with:"other"))
        XCTAssertNil(uncertain.handle)
        XCTAssertNil(uncertain.author)
    }

    func testEditorialPagesAreNotVideoPostsThreadRepliesOrRouteReviews() async throws {
        let address = "ir.kuaishou.com/news-releases/news-release-details/example/"
        let markup = """
        <article class=node--type-nir-news>
        <div class=field--name-field-nir-news-title><div class=field__item>Announcement</div></div>
        <div class=field--name-field-nir-news-date><div class=field__item>2024.06.16</div></div>
        <div class=node__content><p>News item</p><p id=PURL><img src=/icon.png></p></div></article>
        """
        let news = try await parse(address,markup)
        XCTAssertEqual(news.markdown,"News item")
        XCTAssertEqual(news.sourceKind,"文章")
        XCTAssertEqual(news.publishedText,"2024.06.16")
        XCTAssertTrue(news.assets.isEmpty)
        let teaser = try await parse(address,markup.replacingOccurrences(of:"News item",with:"<a href='https://mp.weixin.qq.com/s/example'>Excerpt</a>"))
        XCTAssertEqual(teaser.bodyResult,.partial)
        let forum = try await parse("www.chiphell.com/article-34069-2.html","<div id=article_content>Review section</div><div class=t_f>Other reply</div>")
        XCTAssertEqual(forum.sourceID,"review/34069/2")
        XCTAssertEqual(forum.markdown,"Review section")
        let journal = try await parse("www.alltrails.com/blog/walk","<div class=trail-description>Another route</div><article>Blog post</article>")
        XCTAssertEqual(journal.sourceID,"blog/walk")
        XCTAssertEqual(journal.markdown,"Blog post")
    }

    func testSharedWorkReadsOnlyTheMatchingCaptionAndPoster() async throws {
        func card(_ key:String) -> String {
            """
            <section class=video-detail data-photo-id="\(key)"><span class=user-name>Person \(key)</span>
            <time datetime='2024-01-02T11:00:00Z'></time><video poster='/\(key).jpg' src='/never.mp4'></video>
            <p class=caption>Clip \(key)</p></section>
            """
        }
        let page = "www.kuaishou.com/short-video/abc"
        let chosen = try await parse(page,"<title>短视频-快手</title>" + card("other")+card("abc"))
        XCTAssertEqual(chosen.markdown,"Clip abc")
        XCTAssertEqual(chosen.author,"Person abc")
        XCTAssertNotNil(chosen.published)
        XCTAssertEqual(chosen.pictures.compactMap(\.source),["https://www.kuaishou.com/abc.jpg"])
        XCTAssertEqual(chosen.assets.filter { $0.role == .video }.compactMap(\.source),["https://" + page])
        for rejected in [card("other"),card("abc")+card("abc")] {
            let item = try await parse(page,rejected)
            XCTAssertTrue(item.markdown.isEmpty && item.assets.isEmpty)
        }
    }

    func testChiphellDiscussionRejectsMissingOPAndMismatchedPost() async throws {
        let page = "www.chiphell.com/thread-42-1-1.html"
        let post = """
        <div id=post_9><span id=postnum9>楼主</span><div class=authi>
        <a class=xw1 href="/space-uid-42.html">Ada</a><em id=authorposton9>发表于 2024-08-19 13:00</em></div>
        <div class=t_f id=postmessage_9>First floor</div></div>
        """
        let topic = try await parse(page,"<div id=postlist>" + post + "<div id=post_10><div class=t_f>Other</div></div></div>")
        XCTAssertEqual(topic.markdown,"First floor")
        XCTAssertEqual(topic.author,"Ada")
        XCTAssertEqual(topic.handle,"42")
        XCTAssertEqual(topic.publishedText,"2024-08-19 13:00")
        XCTAssertNotNil(topic.published)
        for bad in [post.replacingOccurrences(of:"楼主",with:"2楼"),post.replacingOccurrences(of:"postmessage_9",with:"postmessage_7")] {
            let item = try await parse(page,"<div id=postlist>" + bad + "</div>")
            XCTAssertTrue(item.markdown.isEmpty && item.author == nil)
        }
    }

    func testNetEaseMobileKeepsArticleAndOrderedPicturesOnly() async throws {
        let address = "m.163.com/dy/article/ABC123.html"
        let page = """
        <html data-id="ABC123"><head><link rel="canonical" href="https://www.163.com/dy/article/ABC123.html">
        <meta property="og:image" content="https://nimg.ws.126.net/?url=http%3A%2F%2Fdingyue.ws.126.net%2Fone.jpg&amp;thumbnail=750x800">
        <meta property="og:description" content="Promotional card"></head><body>
        <article class="article js-article"><header><h1 class="article-title">Remote work</h1>
        <section class="article-info"><a class="author-homePage" href="/news/sub/T123456.html">Publisher</a></section></header>
        <section class="article-body js-article-body"><p>The story</p>
        <figure><img src="/images/2022/empty.png" data-src="http://dingyue.ws.126.net/one.jpg">
        <div class="js-open-app">App link</div></figure>
        <img src="/images/2022/empty.png"><img data-src="https://dingyue.ws.126.net/two.jpg"></section>
        <div class="js-pay-wrap"></div></article><article>Suggested story</article></body></html>
        """
        let clip = try await parse(address,page)
        XCTAssertEqual(clip.title,"Remote work")
        XCTAssertEqual(clip.handle,"T123456")
        XCTAssertEqual(clip.bodyResult,.saved)
        XCTAssertTrue(clip.markdown.contains("The story"))
        XCTAssertFalse(clip.markdown.contains("Suggested") || clip.markdown.contains("App link"))
        XCTAssertEqual(clip.pictures.compactMap(\.source),["http://dingyue.ws.126.net/one.jpg","https://dingyue.ws.126.net/two.jpg"])
        for host in ["dingyue.ws.126.net","dingyue.ws.126.net.example.org"] {
            let request = PublicWeb.pictureRequest(URL(string:"http://" + host + "/one.jpg")!,page:URL(string:"https://" + address))
            XCTAssertEqual(request.url?.scheme,host == "dingyue.ws.126.net" ? "https" : "http")
        }
        for other in [page.replacingOccurrences(of:"data-id=\"ABC123\"",with:"data-id=\"DIFFERENT\""),
                      page.replacingOccurrences(of:"ABC123.html",with:"OTHER.html"),
                      page.replacingOccurrences(of:"js-pay-wrap\">",with:"js-pay-wrap\">Subscribe")] {
            let blocked = try await parse(address,other)
            XCTAssertEqual(blocked.bodyResult,.failed)
            XCTAssertTrue(blocked.markdown.isEmpty && blocked.assets.isEmpty)
        }
    }

    func testChiphellFloorSuffixAndDeferredAttachment() async throws {
        let page = "www.chiphell.com/thread-42-1-1.html"
        let article = """
        <div id=postlist><div id=post_4><a id=postnum4><em>1</em><sup>#</sup></a>
        <div class=t_f id=postmessage_4>Recipe
        <img id=aimg_4 inpost=1 src="static/image/common/none.gif" file="https://static.chiphell.com/forum/food.jpg">
        <div class=aimg_tip>Unrelated<img src="/small.jpg"></div>
        <img id=aimg_8 inpost=1 src="static/image/common/none.gif" file="https://static.chiphell.com.example.net/forum/other.jpg">
        </div></div></div>
        """
        let clip = try await parse(page,article)
        XCTAssertEqual(clip.pictures.compactMap(\.source),["https://static.chiphell.com/forum/food.jpg"])
        XCTAssertFalse(clip.markdown.contains("Unrelated"))
        let reply = try await parse(page,article.replacingOccurrences(of:"<em>1",with:"<em>11"))
        XCTAssertEqual(reply.bodyResult,.failed)
    }

    func testSnowballPermalinkAndTimestampsMustBelongToOneVisiblePost() async throws {
        let page = "xueqiu.com/22/34"
        let html = """
        <title>Design - 雪球</title><link rel=icon href="http://assets.xueqiu.com/images/favicon.png">
        <div class=single-status id=status_34><div class=detail><a href=/writer data-name=Author>Author</a>
        <h3>Design</h3><div class=statusContent>Printed<span hidden>Unrelated</span></div></div>
        <div class=meta><a class=editTime href=/22/34>修改于04-29 08:17</a></div></div>
        <script>SNB.data.status = {"target":"/22/34","user_id":22,"id":34,"created_at":1383582814000,"edited_at":1398730603000,"text":"Hidden"};</script>
        """
        XCTAssertEqual(try PageAdapter.importedPostURL(html)?.absoluteString,"https://" + page)
        let clip = try await parse(page,html)
        XCTAssertEqual(clip.title,"Design")
        XCTAssertEqual(clip.markdown,"Printed")
        XCTAssertEqual(clip.author,"Author")
        XCTAssertEqual(clip.published?.timeIntervalSince1970,1383582814)
        XCTAssertEqual(clip.modified?.timeIntervalSince1970,1398730603)
        let noDate = try await parse(page,html.replacingOccurrences(of:"\"user_id\":22",with:"\"user_id\":23"))
        XCTAssertNil(noDate.published)
        XCTAssertNil(noDate.modified)
        for other in [html + html, html.replacingOccurrences(of:"status_34",with:"status_30"),
                      html.replacingOccurrences(of:"\"text\":",with:"\"blocked\":true,\"text\":")] {
            XCTAssertThrowsError(try PageAdapter.importedPostURL(other))
            let bad = try await parse(page,other)
            XCTAssertEqual(bad.bodyResult,.failed)
            XCTAssertTrue(bad.markdown.isEmpty)
        }
    }

    func testVisibleColumnRequiresBoundariesAndExcludesReplies() async throws {
        let address = "xueqiu.com/123/456"
        let page = """
        <h1>Example column</h1><p>作者：First</p>
        <p>发布于:2024-02-10 09:10 雪球 转发：1 回复：2 喜欢：3</p>
        <p>Image</p><p>Long enough paragraph about a book.</p>
        <h2>全部讨论</h2><p>Other reader</p>
        """
        let item = try await parse(address,page)
        XCTAssertEqual(item.markdown,"Long enough paragraph about a book.")
        XCTAssertEqual(item.author,"First")
        XCTAssertEqual(item.publishedText,"2024-02-10 09:10")
        XCTAssertEqual(item.bodyResult,.partial)
        XCTAssertTrue(item.comments.isEmpty)
        for blocked in [page+page,page.replacingOccurrences(of:"Image",with:"登录后查看"),
                        page.replacingOccurrences(of:"全部讨论",with:"更多内容"),
                        "<link rel=canonical href='/123/000'>" + page] {
            let rejected = try await parse(address,blocked)
            XCTAssertTrue(rejected.markdown.isEmpty)
        }
    }

    func testXueqiuSharedTimelineNeedsOneMatchingPermalink() async throws {
        let path = "xueqiu.com/123/456"
        func card(_ post:String) -> String {
            """
            <article><header><a href="/123/\(post)"><time>Today</time></a></header>
            <div class=status-content>Post \(post)</div></article>
            """
        }
        let focused = try await parse(path,card("123") + card("456"))
        XCTAssertEqual(focused.markdown,"Post 456")
        for html in [card("123"),card("456") + card("456"),"<div class=status-content>A</div><div class=status-content>B</div>"] {
            let failed = try await parse(path,html)
            XCTAssertTrue(failed.markdown.isEmpty)
            XCTAssertEqual(failed.bodyResult,.failed)
        }
    }

    func testDiscordNeverFallsBackToTheChannelOrAnotherMessage() async throws {
        let address = "discord.com/channels/1/2/3"
        let post = "<div id=message-content-3>Message</div>"
        for markup in [post + post,"<div id=message-content-4>Other</div>","<div hidden>\(post)</div>"] {
            let item = try await parse(address,"<meta property='og:description' content='Private'><article>Channel</article>" + markup)
            XCTAssertEqual(item.bodyResult,.failed)
            XCTAssertTrue(item.markdown.isEmpty && item.assets.isEmpty)
        }
    }

    func testLofterEditorialSelectionDoesNotAdoptFirstArtistOrRecommendations() async throws {
        let html = """
        <title>Editorial title | LOFTER（乐乎）</title><meta name=author content=netease>
        <div class=g-mn><div class="g-boxv2 g-template2">
        <div class=m-hd><p class=intro>Editorial introduction</p></div>
        <div class=m-bd><div class=m-item><h2>Profile</h2>
        <div class=blog><div class=author><img src="/avatar.jpg"><span class=name>Guest</span></div>
        <img src="/painting.jpg"><a class=linkto href="https://maker.lofter.com/post/a_1"></a>
        <a class=linkto href="https://ad.example.org/post/a_1">Promotion</a></div>
        </div></div><div class=m-ft>Bottom share controls</div></div></div>
        <div class=g-boxv2>Another collection</div>
        """
        let entry = try await parse("www.lofter.com/selection?id=100&type=2",html)
        XCTAssertEqual(entry.sourceID,"selection/100")
        XCTAssertEqual(entry.title,"Editorial title")
        XCTAssertNil(entry.author)
        XCTAssertEqual(entry.bodyResult,.partial)
        XCTAssertTrue(entry.markdown.contains("Editorial introduction"))
        XCTAssertTrue(entry.markdown.contains("https://maker.lofter.com/post/a_1"))
        XCTAssertEqual(entry.pictures.compactMap(\.source),["https://www.lofter.com/painting.jpg"])
        for excluded in ["Promotion","Bottom share controls","Another collection"] {
            XCTAssertFalse(entry.markdown.contains(excluded))
        }
        let ambiguous = try await parse("www.lofter.com/selection?id=100&id=101",html)
        XCTAssertNil(ambiguous.sourceID)
        XCTAssertFalse(ambiguous.markdown.contains("Editorial introduction"))
        let shell = try await parse("www.lofter.com/selection?id=102","<title>Collection</title><meta name=description content=LOFTER品质生活内容专题>")
        XCTAssertTrue(shell.markdown.isEmpty)
    }

    func testPublicFailuresAreActionableWithoutLeakingResponseData() throws {
        let url = try XCTUnwrap(URL(string:"https://example.org/post?token=private"))
        for (status,hint) in [(302,"跳转"),(403,"阅读权限"),(404,"检查链接"),(429,"稍后"),(503,"服务")] {
            let response = try XCTUnwrap(HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,
                                                        headerFields:["Location":"https://example.org/private"]))
            XCTAssertThrowsError(try PublicWeb.requireSuccess(response)) { error in
                XCTAssertTrue(error.localizedDescription.contains(hint))
                XCTAssertFalse(error.localizedDescription.contains("private"))
            }
        }
    }

    func testWeiboArticleRequiresPublicScopeAndStableIdentity() async throws {
        let address = "weibo.com/ttarticle/p/show?id=230940001"
        let flags = ["isPay","isSinglePayNew","isMask","isVClub","isLogin"]
            .map { "$CONFIG['\($0)'] = '0';" }.joined(separator:"\n")
        let visible = """
        <div class="WB_artical"><div class=main_editor>
        <div class=title node-type=articleTitle>Sky survey</div>
        <div class=authorinfo><span class=author1><a href="/u/123">Observatory</a></span>
        <span class=time bjtimestamp=1748692800>2025-05-31</span></div>
        <div node-type=contentBody><p>The telescope</p><div style="display:none">Ad</div></div>
        </div><article>Suggested work</article></div>
        """
        let raw = "<head><script>\(flags)</script></head>" +
            visible.replacingOccurrences(of:"node-type=contentBody",with:"node-type=contentBody style='visibility: hidden'") +
            "<a action-type=maskFollow action-data='refer_flag=2309400003_230940001'>Follow</a>"
        for input in [visible,raw] {
            let result = try await parse(address,input)
            XCTAssertEqual(result.markdown,"The telescope")
            XCTAssertEqual(result.sourceID,"article/230940001")
            XCTAssertEqual(result.author,"Observatory")
            XCTAssertEqual(result.publishedText,"2025-05-31")
            XCTAssertEqual(result.sourceKind,"文章")
            XCTAssertEqual(result.bodyResult,.partial)
        }
        for input in [raw.replacingOccurrences(of:"isMask'] = '0",with:"isMask'] = '1"),
                      raw.replacingOccurrences(of:"isPay'] = '0",with:"isPay'] = '1"),
                      raw.replacingOccurrences(of:"230940001",with:"230940002"),
                      raw.replacingOccurrences(of:flags,with:""),visible + visible] {
            let locked = try await parse(address,input)
            XCTAssertTrue(locked.markdown.isEmpty && locked.assets.isEmpty)
            XCTAssertEqual(locked.bodyResult,.failed)
        }
        let ambiguous = try await parse(address + "&id=6",raw)
        XCTAssertNil(ambiguous.sourceID)
        XCTAssertTrue(ambiguous.markdown.isEmpty)
    }

    func testSavedAlbumUsesOnlyMatchingIdentityAndIntro() async throws {
        let album = """
        <head><link rel=canonical href="https://y.qq.com/n/ryqq/index.html"></head>
        <div class=mod_data><h1 class=data__name_txt>Sample</h1>
        <li class=data_info__item_song>发行时间： 2021-05-07</li></div>
        <div class=mod_about><h3 class=about__tit>简介</h3>
        <div class=about__cont>Public album notes</div></div>
        <div class=mod_songlist>Track listing</div>
        <script>window.__INITIAL_DATA__ ={"detail":{"title":"Sample","picurl":"test","id":20,"albumMid":"001234567890ab","singer":[]}}</script>
        """
        let path = "y.qq.com/n/ryqq/albumDetail/001234567890ab"
        XCTAssertEqual(try PageAdapter.importedPostURL(album)?.absoluteString,"https://" + path)
        let parsed = try await parse(path,album)
        XCTAssertEqual(parsed.markdown,"Public album notes")
        let mobile = "i.y.qq.com/n2/m/share/details/album.html?albummid=001234567890ab"
        let shared = try await parse(mobile,album)
        XCTAssertEqual(shared.sourceID,parsed.sourceID)
        XCTAssertEqual(shared.markdown,parsed.markdown)
        let redirected = try await parse("i2.y.qq.com/n3/other/pages/details/album.html?albummid=001234567890ab",album)
        XCTAssertEqual(redirected.sourceID,parsed.sourceID)
        let conflict = try await parse(mobile + "&albummid=001234567890ac",album)
        XCTAssertNil(conflict.sourceID)
        XCTAssertTrue(conflict.markdown.isEmpty)
        XCTAssertEqual(parsed.publishedText,"2021-05-07")
        XCTAssertEqual(parsed.bodyResult,.partial)
        let mismatch = try await parse(path + "c",album)
        XCTAssertTrue(mismatch.markdown.isEmpty)
        XCTAssertNil(try PageAdapter.importedPostURL(album.replacingOccurrences(of:">Sample<",with:">Other<")))
    }

    func testSharedPageRejectsOtherPostsAndMarketIndex() async throws {
        for (page,wrong) in [
            ("xueqiu.com/123/456","/hq"),
            ("www.chiphell.com/thread-76-1-1.html","/thread-77-1-1.html"),
            ("www.kuaishou.com/short-video/aa","/short-video/bb"),
            ("www.alltrails.com/trail/us/mountain","/trail/us/river"),
            ("www.behance.net/gallery/10/first","/gallery/20/next")
        ] {
            let item = try await parse(page,"<meta property='og:url' content='\(wrong)'><meta property='og:description' content='Other content'>")
            XCTAssertEqual(item.bodyResult,.failed)
            XCTAssertTrue(item.markdown.isEmpty)
        }
    }

    func testAttractionAddressExcludesListingsAndReviews() async throws {
        let url = "www.tripadvisor.com/Attraction_Review-g23-d111-Reviews-Garden.html"
        let html = """
        <link rel=alternate hreflang=en href="http://\(url)">
        <h1 id=HEADING property=name>Garden</h1><span class=savesHover data-locationid=111></span>
        <div class=above_fold_listing_details><div class="detail_section info">
        <address><span property=address><span property=streetAddress>Main Street</span>
        <span property=addressLocality>Town</span></span></address></div></div>
        <span itemprop=address>Nearby shop</span><article>Other review</article>
        """
        XCTAssertEqual(try PageAdapter.importedPostURL(html)?.absoluteString,"http://" + url)
        let parsed = try await parse(url,html)
        XCTAssertEqual(parsed.title,"Garden")
        XCTAssertEqual(parsed.markdown,"Main Street Town")
        XCTAssertEqual(parsed.bodyResult,.partial)
        XCTAssertNil(try PageAdapter.importedPostURL(html.replacingOccurrences(of:"locationid=111",with:"locationid=112")))
        let other = try await parse(url.replacingOccurrences(of:"d111",with:"d112"),html)
        XCTAssertTrue(other.markdown.isEmpty)
    }

    func testPenCardBindsPreviewAndRejectsPlaceholder() async throws {
        let html = """
        <meta property="og:url" content="https://codepen.io/artist/details/abc">
        <meta property="og:title" content="Landscape"><meta property="og:description" content="Scene notes">
        <meta property="og:image" content="https://shots.codepen.io/artist/pen/abc-800.jpg">
        <iframe>Demo</iframe><div class=pen-details>Editor settings</div><div class=pen-details>Privacy</div>
        """
        let parsed = try await parse("codepen.io/artist/pen/abc",html)
        XCTAssertEqual(parsed.markdown,"Scene notes")
        XCTAssertEqual(parsed.handle,"artist")
        XCTAssertEqual(parsed.assets.map(\.role),[.thumbnail])
        let other = try await parse("codepen.io/artist/pen/def",html)
        XCTAssertTrue(other.markdown.isEmpty && other.assets.isEmpty)
        let placeholder = try await parse("codepen.io/artist/pen/abc",html.replacingOccurrences(of:"Scene notes",with:"..."))
        XCTAssertTrue(placeholder.markdown.isEmpty)
    }

    func testTiebaFloorScope() async throws {
        func floor(_ n:Int) -> String {
            """
            <div class=l_post><div class=d_post_content>Floor \(n)</div>
            <span class=tail-info>\(n)楼</span><span class=tail-info>2024-02-05 08:1\(n)</span></div>
            """
        }
        let first = try await parse("tieba.baidu.com/p/821","<title>Topic</title>" + floor(1) + floor(2))
        XCTAssertEqual(first.markdown,"Floor 1")
        XCTAssertEqual(first.publishedText,"2024-02-05 08:11")
        let reply = try await parse("tieba.baidu.com/p/821","<title>Topic</title>" + floor(2))
        XCTAssertFalse(reply.markdown.contains("Floor 2"))
        XCTAssertNil(reply.publishedText)
    }

    func testBylinesAreBoundToTheSharedWork() async throws {
        let social = "<meta property='og:title' content='Author (@maker) on Threads'><meta property='og:description' content='The original post'>"
        let owner = try await parse("www.threads.com/@maker/post/abc",social)
        XCTAssertEqual(owner.author,"Author")
        XCTAssertEqual(owner.handle,"@maker")
        let other = try await parse("www.threads.net/@other/post/abc",social)
        XCTAssertNil(other.author)
        let art = "<meta name='twitter:title' content='Blue by day'><meta name='twitter:description' content='Blue by day by Artist'>"
        let work = try await parse("www.pixiv.net/artworks/123",art)
        XCTAssertEqual(work.author,"Artist")
        let mismatched = try await parse("www.pixiv.net/artworks/124",art.replacingOccurrences(of:"day by",with:"night by"))
        XCTAssertNil(mismatched.author)
    }

    func testWorkBindingsAcrossSchemaAndPageMetadata() async throws {
        func ld(_ data:String) -> String { "<title>Details</title><script type='application/ld+json'>" + data + "</script>" }
        let question = "zhidao.baidu.com/question/343.html"
        let json = """
        {"@type":"QAPage","mainEntity":{"@type":"Question","name":"How does this work?",
        "mainEntityOfPage":{"@id":"https://\(question)"},"acceptedAnswer":{"@type":"Answer",
        "url":"/question/343/answer/33.html","author":{"name":"Reporter"},"text":"A verified example."},
        "suggestedAnswer":{"@type":"Answer","text":"Do not promote this."}}}
        """
        let accepted = try await parse(question,ld(json))
        XCTAssertEqual(accepted.markdown,"采纳回答 · Reporter\n\nA verified example.")
        XCTAssertEqual(accepted.bodyResult,.partial)
        for change in [json.replacingOccurrences(of:"/343/answer",with:"/344/answer"),
                       json.replacingOccurrences(of:"343.html",with:"345.html"),
                       json.replacingOccurrences(of:"\"author\":",with:"\"isAccessibleForFree\":false,\"author\":")] {
            let mismatch = try await parse(question,ld(change))
            XCTAssertFalse(mismatch.markdown.contains("verified example"))
        }
        let pen = try await parse("codepen.io/ada/pen/abc",ld("""
            [{"@type":"SoftwareSourceCode","url":"/other/pen/abc","description":"Wrong account"},
             {"@type":"SoftwareSourceCode","url":"/ada/details/abc","description":"Selected animation","text":"editor contents"}]
            """))
        XCTAssertEqual(pen.markdown,"Selected animation")
        let shot = try await parse("dribbble.com/shots/55",ld("""
            [{"@type":"VisualArtwork","mainEntityOfPage":"/shots/66","description":"Wrong"},
             {"@type":"VisualArtwork","mainEntityOfPage":"/shots/55","description":"Right"}]
            """))
        XCTAssertEqual(shot.markdown,"Right")
        let film = try await parse("trakt.tv/shows/test/seasons/1/episodes/2",ld("""
            {"@type":"TVEpisode","name":"The trip","episodeNumber":2,"partOfSeries":{"name":"The journey"},"description":"On a train."}
            """))
        XCTAssertTrue(film.matches("The journey") && film.matches("集号 · 2"))
        let shop = try await parse("www.yelp.com/biz/test",ld("""
            {"@type":"Bakery","name":"Loaf","address":{"streetAddress":"14 First Street","addressLocality":"Oakland"}}
            """))
        XCTAssertTrue(shop.markdown.contains("14 First Street"))
        let forum = try await parse("www.xiaoheihe.cn/bbs/post_share?link_id=123456",
            "<link rel=canonical href='/app/bbs/link/999999'><div class=hb-article>Other article</div>")
        XCTAssertEqual(forum.bodyResult,.failed)
        XCTAssertTrue(forum.markdown.isEmpty)
        let locked = try await parse("www.xiaoheihe.cn/app/bbs/link/123456",ld("""
            {"@type":"DiscussionForumPosting","url":"/app/bbs/link/123456","isAccessibleForFree":false}
            """) + "<div class=hb-article>Restricted text</div>")
        XCTAssertEqual(locked.bodyResult,.failed)
        XCTAssertTrue(locked.markdown.isEmpty)
    }

    func testPublicWorkMetadataRejectsSiblingPostsAndActiveCode() async throws {
        func markup(_ record:String) -> String {
            "<title>Details</title><script type='application/ld+json'>" + record + "</script>"
        }
        for (address,other,kind) in [
            ("www.kuaishou.com/short-video/ab","/short-video/cd","VideoObject"),
            ("xueqiu.com/123/456","/123/457","SocialMediaPosting"),
            ("www.chiphell.com/thread-42-1-1.html","/thread-43-1-1.html","DiscussionForumPosting")
        ] {
            let page = markup("""
            [{"@type":"\(kind)","url":"\(other)","description":"Wrong work"},
             {"@type":"\(kind)","url":"https://\(address)","description":"Right work"}]
            """)
            let clip = try await parse(address,page)
            XCTAssertEqual(clip.markdown,"Right work")
        }
        let pen = try await parse("codepen.io/artist/pen/xyz",markup("""
            {"@type":"SoftwareSourceCode","programmingLanguage":{"name":"CSS"},"description":"Motion study",
            "text":"editor payload","codeSampleType":"example"}
            """) + "<article>Rendered demo</article>")
        XCTAssertTrue(pen.markdown.contains("Motion study"))
        XCTAssertTrue(pen.markdown.contains("CSS"))
        XCTAssertFalse(pen.markdown.contains("payload"))
        XCTAssertFalse(pen.markdown.contains("demo"))
        let album = try await parse("y.qq.com/n/ryqq/albumDetail/a1",markup("""
            {"@type":"MusicAlbum","byArtist":{"name":"Group"},"text":"Unrelated text"}
            """) + "<div class=mod_songlist>List</div>")
        XCTAssertEqual(album.author,"Group")
        XCTAssertEqual(album.markdown,"艺人 · Group")
        let itinerary = try await parse("www.alltrails.com/trail/us/state/day-hike",markup("""
            [{"@type":"Review","reviewBody":"Wrong review"},
            {"@type":"TouristTrip","itinerary":{"@type":"Place","name":"The Gorge"}}]
            """))
        XCTAssertEqual(itinerary.markdown,"路线地点 · The Gorge")
    }

    func testMobileVideoRequiresMatchingVisibleTitleAndVID() async throws {
        let url = "m.v.qq.com/x/m/play?vid=p3353dbvy6v"
        let sample = """
        <link rel=canonical href="https://m.v.qq.com/x/m/play?cid=&amp;vid=p3353dbvy6v">
        <meta property="og:title" content="【腾讯视频】 测试影片">
        <meta property="og:description" content="undefined">
        <meta itemprop="image" content="//puui.qpic.cn/vpic_cover/different/other.jpg">
        <div id="universal_video_desc"><div class=video-desc-title>测试影片</div>
        <div class=sub-title><div class=desc>测试账号</div><div class=desc>· 2024年5月1日上传</div></div></div>
        """
        let card = try await parse(url,sample)
        XCTAssertEqual(card.author,"测试账号")
        XCTAssertNil(card.published)
        XCTAssertEqual(card.uploadedText,"2024年5月1日")
        XCTAssertFalse(card.markdown.contains("undefined"))
        XCTAssertEqual(card.assets.map(\.role),[.video])
        for different in [sample.replacingOccurrences(of:"p3353dbvy6v",with:"p0026od7h45"),
                          sample.replacingOccurrences(of:"】 测试影片",with:"】 其他影片"),
                          sample.replacingOccurrences(of:"class=sub-title",with:"class=sub-title hidden")] {
            let invalid = try await parse(url,different)
            XCTAssertEqual(invalid.bodyResult,.failed)
            XCTAssertTrue(invalid.assets.isEmpty)
        }
    }

    func testNewsPermalinksRespectArticleIdentityAcrossHosts() async throws {
        let error = try await parse("m.v.qq.com/x/cover/x/j5ma1rs6x24v1ua/p0026od7h45.html","<title>页面错误</title><meta property='og:description' content='Promotion'>")
        XCTAssertEqual(error.bodyResult,.failed)
        XCTAssertTrue(error.markdown.isEmpty && error.assets.isEmpty)
        let story = "news.qq.com/rain/a/20261225A068WK00"
        let meta = "<meta property='og:url' content='https://view.inews.qq.com/k/20261225A068WK00'>"
        let body = "<article>A single news story</article>"
        let article = try await parse(story,meta + body)
        XCTAssertEqual(article.markdown,"A single news story")
        let other = try await parse("new.qq.com/rain/a/20240716A02WBD00",meta + body)
        XCTAssertEqual(other.bodyResult,.failed)

        let column = "user.guancha.cn/main/content?id=505352"
        let post = try await parse(column + "&from=share",body)
        XCTAssertEqual(post.sourceID,"column/505352")
        XCTAssertEqual(post.sourceKind,"文章")
        let path = "user.guancha.cn/main/content/id/505352"
        let legacy = try await parse(path,"<link rel=canonical href='https://\(column)'>" + body)
        XCTAssertEqual(legacy.sourceID,post.sourceID)
        XCTAssertEqual(legacy.sourceKind,"文章")
        XCTAssertTrue(RenderedPage.matches(URL(string:"https://" + path)!,clip:post))
        XCTAssertFalse(RenderedPage.matches(URL(string:"https://" + path + "?id=3")!,clip:post))
        let ambiguous = try await parse(column + "&id=4",body)
        XCTAssertNil(ambiguous.sourceID)
        let wrong = try await parse(column,"<link rel=canonical href='https://www.guancha.cn/news/2025_11_12_505352.shtml'>" + body)
        XCTAssertEqual(wrong.bodyResult,.failed)
        XCTAssertTrue(wrong.markdown.isEmpty)
    }

    func testImageGapsDoNotCreateAttachmentsOrDisplaceACompleteCopy() async throws {
        let page = "www.miyoushe.com/ys/article/123"
        let text = "<div class=mhy-article-page__content>Travel log<div class=ql-image-box><img></div></div>"
        let early = try await parse(page,text)
        XCTAssertEqual(early.bodyResult,.saved)
        XCTAssertEqual(early.results["images"],.partial)
        XCTAssertEqual(early.unloadedImages,1)
        XCTAssertTrue(early.pictures.isEmpty)
        var loaded = try await parse(page,text.replacingOccurrences(of:"<img>",with:"<img data-src='https://example.org/a.png'>"))
        loaded.captured = early.captured.addingTimeInterval(-3600)
        XCTAssertNil(loaded.unloadedImages)
        XCTAssertEqual(Clip.preferred([early,loaded])?.id,loaded.id)
        let post = try await parse("www.xiaoheihe.cn/app/bbs/link/123456","""
            <div class=hb-article>Article<img class=img-item src="https://imgheybox.max-c.com/web/bbs/1/thumb.png?size=1">
            <img class=img-item src="https://imgheybox.max-c.com/web/bbs/2/photo.png"></div>
            """)
        XCTAssertEqual(post.pictures.map(\.role),[.thumbnail,.image])
    }

    func testPublicArticleAndSharedWorkIdentity() async throws {
        let mobile = try XCTUnwrap(URL(string:"https://m.miyoushe.com/ys/#/article/51181478"))
        XCTAssertEqual(PageAdapter.publicArticle(mobile)?.absoluteString,"https://www.miyoushe.com/ys/article/51181478")
        for suffix in ["?invite=secret","/replies","?access_token=omit"] {
            XCTAssertNil(PageAdapter.publicArticle(try XCTUnwrap(URL(string:mobile.absoluteString + suffix))))
        }
        let post = """
        <a class=mhy-user-card__link href="/ys/accountCenter/postList?id=123"><span class=mhy-account-title__name>A</span></a>
        <div class=mhy-article-page__content>Official text</div>
        """
        let match = try await parse("www.miyoushe.com/ys/article/51181478",post)
        XCTAssertEqual(match.handle,"123")
        let short = try await parse("www.miyoushe.com/ys/article/51181478",post +
            "<div class=mhy-article-page-updatetime><span>文章发表：11-04</span></div>")
        XCTAssertEqual(short.publishedText,"11-04")
        XCTAssertNil(short.published)
        XCTAssertEqual(match.profile,"https://www.miyoushe.com/ys/accountCenter/postList?id=123")
        let mismatch = try await parse("www.miyoushe.com/ys/article/51181478",
                                        "<link rel=canonical href='/sr/article/51181478'>" + post)
        XCTAssertEqual(mismatch.bodyResult,.failed)
        let thread = "www.reddit.com/r/swift/comments/abc/public/"
        let text = "<shreddit-post id=t3_abc author=Writer><div slot=text-body>Public text</div></shreddit-post>"
        for other in ["/r/another/comments/abc/public/","/r/swift/comments/xyz/other/"] {
            let wrong = try await parse(thread,"<meta property='og:url' content='\(other)'>" + text)
            XCTAssertEqual(wrong.bodyResult,.failed)
            XCTAssertTrue(wrong.markdown.isEmpty)
        }
    }

    func testDailyRequiresThePublishedIssueAndExactTitle() async throws {
        let path = "zhidao.baidu.com/daily/view?id=21"
        let html = """
        <body class=daily-view><div id=j-daily-union-dom>
        <h1 id=daily-title>科普</h1><div class=info><span>2025-03-30</span>
        <a href="/daily/author?un=writer"><span class=name>作者</span></a></div>
        <div id=daily-cont><p>正文</p><div class=detail_statement>平台信息</div></div></div>
        <div class=target-text>其他问答</div>
        <script>require.async(['daily:widget/detail/detail'],function(obj){
        obj.init({id:21,title:'科普',aid:1,focusNum:4,isPreview:'0'});});</script></body>
        """
        let issue = try await parse(path,html)
        XCTAssertEqual(issue.sourceID,"daily/21")
        XCTAssertEqual(issue.author,"作者")
        XCTAssertEqual(issue.markdown,"正文")
        XCTAssertEqual(issue.category,"文章")
        XCTAssertEqual(try PageAdapter.importedPostURL(html)?.absoluteString,"https://" + path)
        for bad in [html.replacingOccurrences(of:"id:21",with:"id:42"),
                    html.replacingOccurrences(of:"'0'",with:"'1'"),
                    html.replacingOccurrences(of:"'科普'",with:"'别篇'"),html+html] {
            let failed = try await parse(path,bad)
            XCTAssertEqual(failed.bodyResult,.failed)
            XCTAssertTrue(failed.assets.isEmpty)
        }
        for query in ["&id=22","&preview=true"] {
            let bad = try await parse(path+query,html)
            XCTAssertEqual(bad.bodyResult,.failed)
        }
    }

    func testStudioStoriesDoNotUseAnIllustratorAsTheWriter() async throws {
        let path = "dribbble.com/stories/2025/03/12/design"
        let html = """
        <link rel=canonical href="https://\(path)">
        <div class=dd-hero-inner>Art by Illustrator<header><h1 class=dd-hero-title>Story</h1>
        <p class=byline>by <a href="/writer">Reporter</a><span class=date>Mar 12, 2025</span></p></header></div>
        <div id=main><div class=post-full><div class=post-content><p>Design notes</p>
        <p class=find-more-prompt>Promotion</p></div></div></div>
        """
        let article = try await parse(path,html)
        XCTAssertEqual(article.author,"Reporter")
        XCTAssertEqual(article.markdown,"Design notes")
        XCTAssertEqual(article.sourceID,"story/2025/03/12/design")
        let wrong = try await parse(path+"s",html)
        XCTAssertEqual(wrong.bodyResult,.failed)
    }

    func testShowNotesOmitAdsAndThePlayer() async throws {
        let path = "blog.codepen.io/2025/02/01/22-guest/"
        let html = """
        <link rel=canonical href="https://\(path)">
        <header class=podcast-header><h1>22 Guest</h1></header>
        <article class="podcast-text status-publish"><p class=wp-block-paragraph>Introduction</p>
        <ul><li><a href="https://codepen.io/user/pen/abc">Demo</a></li></ul>
        <audio src="/unknown"></audio><p>Advertisement</p><h2>Transcript</h2></article>
        """
        let show = try await parse(path,html)
        XCTAssertEqual(show.category,"播客")
        XCTAssertEqual(show.bodyResult,.partial)
        XCTAssertTrue(show.markdown.contains("user/pen/abc"))
        XCTAssertFalse(show.markdown.contains("Advertisement"))
        XCTAssertTrue(show.assets.isEmpty)
        let other = try await parse(path,html.replacingOccurrences(of:"22-guest",with:"23-other"))
        XCTAssertEqual(other.bodyResult,.failed)
    }

    func testDatedNewsRequiresArticleAndVisibleClockAgreement() async throws {
        let path = "www.guancha.cn/News/2026_01_02_123.shtml"
        let html = """
        <script type="application/ld+json">{"@context":"https://ziyuan.baidu.com/contexts/cambrian.jsonld",
        "@id":"https://\(path)","pubDate":"2026-01-02 15:16:17"}</script>
        <div class="time fix"><span>2026-01-02 15:16:17</span></div>
        <div class="content all-txt"><p>【文/观察者网 甲】</p><p>本报记者从市政部门了解到的最新消息。</p></div>
        """
        XCTAssertEqual(try PageAdapter.importedPostURL(html)?.absoluteString,"https://" + path)
        let news = try await parse(path,html)
        XCTAssertEqual(news.author,"甲")
        XCTAssertEqual(news.published,ISO8601DateFormatter().date(from:"2026-01-02T07:16:17Z"))
        let conflict = try await parse(path,html.replacingOccurrences(of:"17</span>",with:"18</span>"))
        XCTAssertNil(conflict.published)
        let other = try await parse(path.replacingOccurrences(of:"123",with:"456"),html)
        XCTAssertEqual(other.bodyResult,.failed)
        XCTAssertNil(try PageAdapter.importedPostURL(html.replacingOccurrences(of:"www.guancha.cn",with:"www.guancha.cn.example")))
    }

    func testSpecificAnswerIgnoresQuestionAndOtherAuthors() async throws {
        let path = "zhidao.baidu.com/question/123/answer/789"
        let html = """
        <link rel=canonical href="https://\(path).html"><meta name=author content=提问者>
        <meta itemprop=datePublished content="2024-01-02 13:14:15">
        <div id=best-answer-123><span class=wgt-replyer-all-uname>其他用户</span></div>
        <div id=best-answer-789><span class=wgt-replyer-all-uname>答主</span>
        <span class=wgt-replyer-all-time>2025-01-02</span><div id=target-content-789>指定的回答正文。</div></div>
        """
        for suffix in ["",".html"] {
            let clip = try await parse(path + suffix,html)
            XCTAssertEqual(clip.sourceID,"123/answer/789")
            XCTAssertEqual(clip.author,"答主")
            XCTAssertEqual(clip.publishedText,"2025-01-02")
            XCTAssertEqual(clip.markdown,"指定的回答正文。")
        }
        let missing = try await parse(path,html.replacingOccurrences(of:"best-answer-789",with:"best-answer-456"))
        XCTAssertNil(missing.author)
        XCTAssertNil(missing.publishedText)
        let duplicate = try await parse(path,html + "<div id=target-content-789>另一个版本</div>")
        XCTAssertEqual(duplicate.bodyResult,.failed)
        let other = try await parse(path,html.replacingOccurrences(of:"789.html",with:"456.html"))
        XCTAssertEqual(other.bodyResult,.failed)
    }

    func testLegacyRedditTimeCannotCrossPostsOrExposeHiddenAuthors() async throws {
        let path = "www.reddit.com/r/test/comments/abc/topic/"
        let html = """
        <div class=Post id=t3_abc><a data-click-id=timestamp href="https://\(path)">yesterday</a>
        <h1>Topic</h1><div data-test-id=post-content><p>Body of a public post.</p></div></div>
        <script id=data>window.___r = {"posts":{"models":{"t3_abc":{"author":"Hidden","created":1364669184000,
        "id":"t3_abc","title":"Topic","isSponsored":false,"permalink":"https://\(path)"}}}};</script>
        """
        let clip = try await parse(path,html)
        XCTAssertEqual(clip.published?.timeIntervalSince1970,1_364_669_184)
        XCTAssertNil(clip.author)
        for bad in [html.replacingOccurrences(of:"\"Topic\"",with:"\"Other\""),
                    html.replacingOccurrences(of:"false",with:"true"),
                    html.replacingOccurrences(of:"};</script>",with:"};alert(1)</script>")] {
            let other = try await parse(path,bad)
            XCTAssertNil(other.published)
        }
    }

    func testKuaishouMobileWorkIsBoundToOneVisibleCaption() async throws {
        let page = """
        <title>快手</title><div class=work-info-bar><div class=work-info>
        <div class=author><span class=txt>Camera Club</span></div>
        <div class=desc><span>Night sky</span><span>#camera</span></div></div></div>
        <script>window.INIT_STATE = {"one":{"result":1,"photo":{
        "photoType":"VIDEO","photoStatus":0,"caption":"Night sky #camera","userName":"Camera Club",
        "share_info":"userId=private&photoId=3xqwerty1234567","timestamp":1700000000000,
        "coverUrls":[{"url":"https://p2.a.yximgs.com/1.jpg?clientCacheKey=3xqwerty1234567.jpg&token=omit"}],
        "mainMvUrls":[{"url":"https://example.org/never.mp4"}]}}};</script>
        """
        let link = "www.kuaishou.com/short-video/3xqwerty1234567"
        XCTAssertEqual(try PageAdapter.importedPostURL(page)?.absoluteString,"https://" + link)
        let parsed = try await parse(link,page)
        XCTAssertEqual(parsed.markdown,"Night sky #camera")
        XCTAssertEqual(parsed.author,"Camera Club")
        XCTAssertEqual(parsed.published?.timeIntervalSince1970,1700000000)
        XCTAssertEqual(parsed.assets.map(\.role),[.video])
        XCTAssertEqual(parsed.assets.first?.source,"https://" + link)
        for change in [page + page,page.replacingOccurrences(of:"Night sky</span>",with:"Other</span>"),
                       page.replacingOccurrences(of:"photoStatus\":0",with:"photoStatus\":1"),
                       page.replacingOccurrences(of:"photoId=",with:"photoId=other&photoId="),
                       page.replacingOccurrences(of:";</script>",with:";ignored()</script>")] {
            let rejected = try await parse(link,change)
            XCTAssertEqual(rejected.bodyResult,.failed)
            XCTAssertTrue(rejected.markdown.isEmpty && rejected.assets.isEmpty)
        }
        let projected = page.components(separatedBy:"<script>")[0]
            .replacingOccurrences(of:"class=work-info>",with:"class=work-info data-clipflow-work=3xqwerty1234567>")
        let visible = try await parse(link,projected)
        XCTAssertEqual(visible.author,"Camera Club")
        XCTAssertTrue(visible.markdown.contains("Night sky"))
        XCTAssertNil(visible.published)
        XCTAssertEqual(visible.assets.map(\.role),[.video])
        let mismatched = try await parse(link + "a",projected)
        XCTAssertEqual(mismatched.bodyResult,.failed)
        XCTAssertThrowsError(try PageAdapter.importedPostURL(projected))
        let other = try await parse(link + "a",page)
        XCTAssertEqual(other.bodyResult,.failed)
    }

    func testPublicTrailWidgetChecksVisibilityRouteAndLinkBeforeSavingOverview() async throws {
        let address = "www.alltrails.com/widget/trail/us/utah/hill"
        let page = """
        <title>AllTrails</title><meta property="og:description" content="Unrelated map">
        <div data-react-class="MapWidget" data-react-props='{
          "links":[{"path":"/trail/us/utah/hill?"}],
          "atMap":{"trailId":42,"contentPrivacy":"urn:alltrails:visibility:public","hidden":false,"private":false},
          "trail":{"id":42,"name":"Hill","slug":"us/utah/hill","overview":"Valley &amp; ridge ![x](external)",
            "area":{"name":"Canyon"},"routeType":{"name":"Loop"},
            "metadata":{"created":"2022-01-02T00:00:00Z","updated":"2025-06-01T00:00:00Z","status":"A"}},
          "user":{"name":"unrelated"},"mapLayers":{"base":"unrelated"}}'></div>
        """
        let route = try await parse(address,page)
        XCTAssertEqual(route.bodyResult,.partial)
        XCTAssertEqual(route.title,"Hill")
        XCTAssertTrue(route.markdown.contains("Canyon") && route.markdown.contains("Loop"))
        XCTAssertFalse(route.markdown.contains("![") || route.markdown.contains("unrelated"))
        XCTAssertTrue(route.assets.isEmpty)
        XCTAssertNil(route.author)
        XCTAssertNil(route.published)
        XCTAssertNotNil(route.modified)
        for (from,to) in [(":public",":private"),("false","true"),("trailId\":42","trailId\":53"),
                          ("hill?","lake?"),("hill\"","lake\""),("\"A\"","\"D\""),("MapWidget","AccountWidget")] {
            let rejected = try await parse(address,page.replacingOccurrences(of:from,with:to))
            XCTAssertEqual(rejected.bodyResult,.failed,from)
            XCTAssertTrue(rejected.markdown.isEmpty)
        }
        let duplicate = try await parse(address,page + page)
        XCTAssertEqual(duplicate.bodyResult,.failed)
    }

    func testExploreLandingPageIsNotATrail() async throws {
        let url = "www.alltrails.com/explore/trail/us/colorado/burning-bear-trail"
        let meta = "<meta name=description content='Search over 100,000 trails with maps'>"
        let landing = try await parse(url, "<title>AllTrails: Trail Guides &amp; Maps</title>" + meta + "<div class=trail-list>Nearby routes</div>")
        XCTAssertEqual(landing.bodyResult,.failed)
        XCTAssertTrue(landing.markdown.isEmpty)
        let trail = try await parse(url, "<title>Burning Bear | AllTrails</title>" + meta + "<div class=trail-description>Across the meadow and down to the creek</div><div class=trail-list>Nearby routes</div>")
        XCTAssertEqual(trail.markdown,"Across the meadow and down to the creek")
    }

    func testPodcastSummaryCannotComeFromAnotherEpisode() async throws {
        let html = """
        <meta property="og:title" content="The Moon"><meta property="og:description" content="Star Talk · Episode">
        <script type="application/ld+json">{"@type":"PodcastEpisode","url":"https://open.spotify.com/episode/xyz",
        "description":"Recommended episode","datePublished":"2020-01-01"}</script>
        <script type="application/ld+json">{"@type":"PodcastEpisode","url":"https://open.spotify.com/episode/abc",
        "description":"Lunar exploration and the night sky","datePublished":"2024-05-22"}</script>
        """
        let episode = try await parse("open.spotify.com/episode/abc",html)
        XCTAssertEqual(episode.markdown,"Lunar exploration and the night sky")
        XCTAssertEqual(episode.bodyResult,.partial)
        XCTAssertEqual(episode.publishedText,"2024-05-22")
        let artist = "<li><div class=title>创作者</div><div class=content>Studio</div></li>"
        let channel = try await parse("podcasts.apple.com/cn/podcast/test/id123","<title>Show</title><meta name=description content='Series overview'>"+artist)
        XCTAssertEqual(channel.author,"Studio")
    }
}
