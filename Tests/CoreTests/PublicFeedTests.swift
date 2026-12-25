import Foundation
import XCTest
@testable import ClipCore

final class PublicFeedTests: XCTestCase {
    func testPodcastChannelRequiresSelfLinkAndNeverUsesEpisodesOrOwnerEmail() async throws {
        let url = try XCTUnwrap(URL(string:"https://www.ximalaya.com/album/33"))
        XCTAssertEqual(PublicFeed.request(for:url)?.absoluteString,url.absoluteString+".xml")
        for tail in ["album/33?token=abc","album/33#part","sound/33","album/33/44"] {
            XCTAssertNil(PublicFeed.request(for:try XCTUnwrap(URL(string:"https://www.ximalaya.com/"+tail))))
        }
        let page = """
        <rss xmlns:atom="http://www.w3.org/2005/Atom" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel>
        <atom:link href="https://www.ximalaya.com/album/33.xml" type="application/rss+xml" rel="self"/>
        <link>https://www.ximalaya.com/album/33</link><title>Nature talks</title>
        <itunes:author>Ali</itunes:author><itunes:image href="https://fdfs.xmcdn.com/art.jpg"/>
        <description><![CDATA[<p>A series on birds.</p><script>bad()</script>]]></description>
        <itunes:owner><itunes:email>private@example.org</itunes:email></itunes:owner>
        <item><title>Latest episode</title><pubDate>Tue, 17 Mar 2015 16:27:40 GMT</pubDate>
        <enclosure url="https://example.org/test.mp3"/></item></channel></rss>
        """
        let result = try XCTUnwrap(PublicFeed.decode(Data(page.utf8),source:url))
        let html = String(decoding:result.data,as:UTF8.self)
        for unwanted in ["Latest episode","private@","mp3","bad()"] { XCTAssertFalse(html.contains(unwanted)) }
        let clip = try await PageAdapter.forURL(url).parse(html:html,url:url,original:url.absoluteString,mode:.none,limit:0)
        XCTAssertEqual(clip.markdown,"A series on birds.")
        XCTAssertEqual(clip.title,"Nature talks")
        XCTAssertEqual(clip.author,"Ali")
        XCTAssertEqual(clip.assets.map(\.role),[.cover])
        XCTAssertNil(clip.publishedText)
        let linked = page.replacingOccurrences(of:"<pubDate>",with:"<link>https://www.ximalaya.com/sound/28</link><pubDate>")
        let feed = try XCTUnwrap(PublicFeed.decode(Data(linked.utf8),source:url))
        let directory = try await PageAdapter.forURL(url).parse(html:String(decoding:feed.data,as:UTF8.self),url:url,
            original:url.absoluteString,mode:.none,limit:0)
        XCTAssertTrue(directory.markdown.contains("[Latest episode](https://www.ximalaya.com/sound/28)"))
        XCTAssertEqual(directory.title,clip.title)
        XCTAssertEqual(directory.assets.map(\.role),[.cover])
        XCTAssertNil(directory.publishedText)
        let outside = linked.replacingOccurrences(of:"www.ximalaya.com/sound",with:"outside.example/sound")
        let other = try XCTUnwrap(PublicFeed.decode(Data(outside.utf8),source:url))
        XCTAssertFalse(String(decoding:other.data,as:UTF8.self).contains("Latest episode"))
        for bad in [page.replacingOccurrences(of:"33.xml",with:"34.xml"),
                    page.replacingOccurrences(of:"33</link>",with:"44</link>"),
                    page.replacingOccurrences(of:"<title>Nature",with:"<title>Other</title><title>Nature")] {
            XCTAssertNil(PublicFeed.decode(Data(bad.utf8),source:url))
        }
    }

    func testOnlySelectedMediumArticleAndNoPrivateKeys() async throws {
        let url = try XCTUnwrap(URL(string:"https://medium.com/@writer/public-story-123456abcdef"))
        XCTAssertEqual(PublicFeed.request(for:url)?.absoluteString,"https://medium.com/feed/@writer")
        for extra in ["?sk=secret","#private","/other"] {
            XCTAssertNil(PublicFeed.request(for:try XCTUnwrap(URL(string:url.absoluteString + extra))))
        }
        let item = """
        <item><title>Example</title><link>https://medium.com/topic/public-story-123456abcdef?source=rss</link>
        <guid>https://medium.com/p/123456abcdef</guid>
        <dc:creator>Writer</dc:creator><pubDate>Tue, 17 Mar 2015 16:27:40 GMT</pubDate>
        <content:encoded><![CDATA[<p>Visible public article only.</p><script>unwanted()</script>
        <img width="1" src="https://example.org/track"><img src="https://example.org/figure">]]></content:encoded></item>
        """
        func feed(_ rows:String) -> Data {
            Data("""
            <rss xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:content="http://purl.org/rss/1.0/modules/content/"><channel>
            <link>https://medium.com/@writer?source=rss</link>\(rows)</channel></rss>
            """.utf8)
        }
        let other = item.replacingOccurrences(of:"123456abcdef",with:"123456000000")
            .replacingOccurrences(of:"Visible public",with:"UNRELATED")
        let result = try XCTUnwrap(PublicFeed.decode(feed(other+item),source:url))
        XCTAssertEqual(result.finalURL,url)
        let html = String(decoding:result.data,as:UTF8.self)
        for word in ["unwanted","UNRELATED","track"] { XCTAssertFalse(html.contains(word)) }
        let clip = try await PageAdapter.forURL(url).parse(html:html,url:url,original:url.absoluteString,mode:.none,limit:0)
        XCTAssertTrue(clip.markdown.contains("Visible public article only."))
        XCTAssertEqual(clip.assets.first?.source,"https://example.org/figure")
        XCTAssertEqual(clip.author,"Writer")
        XCTAssertEqual(clip.published,ISO8601DateFormatter().date(from:"2015-03-17T16:27:40Z"))
        XCTAssertEqual(clip.bodyResult,.partial)
        for bad in [other, item+item, item.replacingOccurrences(of:"/p/123456abcdef",with:"/p/123456000000"),
                    item.replacingOccurrences(of:"medium.com/topic",with:"example.org/topic")] {
            XCTAssertNil(PublicFeed.decode(feed(bad),source:url))
        }
        XCTAssertNil(PublicFeed.decode(Data("<!DOCTYPE rss>".utf8)+feed(item),source:url))
        XCTAssertNil(PublicFeed.decode(feed(item),source:try XCTUnwrap(URL(string:"https://medium.com/@wrong/public-story-123456abcdef"))))
    }

    func testProductHuntMatchesFullURLAndKeepsOnlyLaunchSummary() async throws {
        let url = try XCTUnwrap(URL(string:"https://www.producthunt.com/products/example"))
        let row = """
        <entry><id>tag:www.producthunt.com,2005:Post/123</id><title>Launch</title>
        <link rel="alternate" type="text/html" href="\(url.absoluteString)"/>
        <content type="html">&lt;p&gt;Offline reading and discovery&lt;/p&gt;&lt;p&gt;Discuss&lt;/p&gt;</content>
        <author><name>Publisher</name></author><published>2026-01-01T09:15:00-08:00</published></entry>
        """
        func parse(_ rows:String) -> Fetch? {
            PublicFeed.decode(Data("<feed xmlns=\"http://www.w3.org/2005/Atom\">\(rows)</feed>".utf8),source:url)
        }
        let result = try XCTUnwrap(parse(row))
        let clip = try await PageAdapter.forURL(url).parse(html:String(decoding:result.data,as:UTF8.self),
            url:url,original:url.absoluteString,mode:.none,limit:0)
        XCTAssertEqual(clip.markdown,"Offline reading and discovery")
        XCTAssertEqual(clip.author,"Publisher")
        XCTAssertEqual(clip.bodyResult,.partial)
        XCTAssertNotNil(clip.published)
        for invalid in [row+row,row.replacingOccurrences(of:"/example",with:"/example-2"),
                        row.replacingOccurrences(of:"www.producthunt.com/products",with:"evil.example/products"),
                        row.replacingOccurrences(of:"type=\"html\"",with:"type=\"xhtml\"")] {
            XCTAssertNil(parse(invalid))
        }
    }

    func testCodePenPublicEditorURLs() throws {
        let id = "0193dae5-fa74-77ba-8827-86f3b88a5c69"
        let editor = try XCTUnwrap(URL(string:"https://codepen.io/editor/chriscoyier/pen/" + id))
        let site = PageAdapter.forURL(editor)
        XCTAssertEqual(site.contentID(editor),id)
        XCTAssertEqual(site.contentID(try XCTUnwrap(URL(string:"https://codepen.io/example/pen/xxExMjr"))),"xxExMjr")
        XCTAssertNil(site.contentID(try XCTUnwrap(URL(string:"https://codepen.io/editor/example/pen/invalid-id"))))
    }
}
