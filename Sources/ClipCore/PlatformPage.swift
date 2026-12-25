import Foundation
import SwiftSoup

extension PageAdapter {
    /// Single-post pages can contain many other articles. A series of equally
    /// plausible candidates falls back to the page's own card instead of the first.
    func platformRoot(_ doc:Document, url:URL?) throws -> Element? {
        try doc.select(".related-posts,.recommended-posts,.recommend-list,.recommendations,.recommend-container,.post-recommend,.related-articles,.advertisement,.ad-container,.sidebar,.comment-list,.comments,#comments,[role=banner],[role=navigation],ins.adsbygoogle").remove()
        if definition?.id == "zhidao", let link = url, let id = contentID(link)?.components(separatedBy:"/answer/").last,
           id.wholeMatch(of:#/[0-9]+/#) != nil {
            return try doc.select("#target-content-\(id)").first()
        }
        let firstPost = ["tieba","nga","52pojie","chiphell"].contains(definition?.id ?? "")
        if firstPost, let url, let page = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{ ["pn","page"].contains($0.name) })?.value, page != "1" { return nil }
        var selectors = body.components(separatedBy:", ")
        selectors.append("[itemprop=articleBody]")
        if definition?.id != "linkedin", ["文章","新闻","图文","百科","问答","帖子","讨论","代码"].contains(definition?.category(url)) {
            selectors.append("article")
        }
        for selector in selectors {
            let candidates = try doc.select(selector)
            guard let first = candidates.first() else { continue }
            if candidates.size() > 1 && !firstPost { continue }
            if try first.hasText() || !first.select("img").isEmpty() { return first }
        }
        return nil
    }

    func blockedPage(_ doc:Document, title:String, url:URL?) throws -> Bool {
        let heading = title.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        let path = url?.path.lowercased() ?? ""
        if ["login","signin","sign-in","accounts/login","account/login","passport/login","checkpoint","captcha","404","auth/login","challenge","sorry","wappass"].contains(where:{ path == "/" + $0 || path.hasPrefix("/" + $0 + "/") }) { return true }
        if ["验证码_","sina visitor system","请登录","用户登录","访问验证","访问异常","访问过于频繁","安全验证","安全中心 - 验证","百度安全验证","系统繁忙","出错啦","页面不存在","内容已删除","风险提示","security check","robot check","attention required","just a moment","access denied","log in to","sign in to","login •","sign up or log in","you've been blocked","page not found","verify you are human","403 forbidden","404 not found","something went wrong"].contains(where:heading.hasPrefix) { return true }
        if ["登录","login","sign in","log in","验证码","captcha","403","404","error","robot or human?"].contains(heading) { return true }
        return try !doc.select("#challenge-running, #challenge-stage, #captcha-container, #biliMainCaptcha, .geetest_panel, .access-denied, .paywall-overlay, [data-testid=paywall]").isEmpty()
    }

    func byline(_ doc:Document) throws -> String? {
        let selector:String
        switch definition?.id {
        case "wechat": selector = "#js_name"
        case "3839": selector = ".artInfo .sp3"
        case "bilibili": selector = ".up-name, .username"
        case "weibo": selector = ".card-wrap .name, .weibo-top .m-text-cut"
        case "zhihu": selector = ".AuthorInfo-name"
        case "v2ex": selector = "#Main .header small a[href^='/member/']"
        case "jike": selector = ".info .title"
        case "cnblogs": selector = "#Header1_HeaderTitle, #author_profile_info a"
        case "csdn": selector = "#uid, .follow-nickName"
        case "github": selector = "[rel=author]"
        case "telegram": selector = ".tgme_widget_message_owner_name, .tgme_page_title"
        case "reddit": return try doc.select("shreddit-post").first()?.field("author")
        case "xiaoyuzhou": selector = ".podcast-title, .podcast-name"
        case "tieba": selector = ".p_author_name"
        case "52pojie","chiphell": selector = ".authi .xw1"
        case "hackernews": selector = ".fatitem .hnuser"
        default: return nil
        }
        return try doc.select(selector).first()?.text().blankNil
    }
}

extension PageAdapter {
    func looksLikeHome(_ title:String) -> Bool {
        let value = title.lowercased()
        return value == name.lowercased() || ["google maps","喜马拉雅-国内专业","oschina - 开源","lofter（乐乎）","tiktok - make your day","腾讯视频 - 首页"].contains(where:value.hasPrefix)
    }

    func cleanSummary(_ text:String?,title:String) -> String {
        guard let summary = text?.blankNil, !looksLikeHome(title) else { return "" }
        let boilerplate = ["AcFun是国内首家","芒果TV-大家都在看","即刻App，享受探索","米游社是米哈游",
                           "国内专业音频分享平台","Discover the magic of the internet at Imgur",
                           "Find local businesses, view maps","View Ride segment | Strava","Insights from Googlers into"]
        if boilerplate.contains(where:summary.hasPrefix) || summary.lowercased() == name.lowercased() { return "" }
        return summary
    }

    /// Narrowly scoped, inert fragments from public pages. Never run JavaScript or load a player.
    func supplement(_ doc:Document, schema:StructuredPost, clip:inout Clip) throws -> (body:Element, cover:String?)? {
        guard broad else { return nil }
        var raw:String?, cover:String?
        switch definition?.id {
        case "blogger":
            let nodes = try doc.select(".post-body [itemprop=articleBody] script[type='text/template']")
            if nodes.size() == 1 { raw = try nodes.first()?.html() }
        case "mastodon":
            if let body = schema.text, body.hasPrefix("<p") { raw = body }
        case "acfun":
            guard let source = clip.sourceID else { return nil }
            for node in try doc.select("#main script") {
                let script = try node.html().trimmingCharacters(in:.whitespacesAndNewlines)
                let prefix = "window.articleInfo = "
                guard script.hasPrefix(prefix), let end = script.range(of:"};"),
                      let data = String(script[..<end.upperBound].dropFirst(prefix.count).dropLast()).data(using:.utf8),
                      data.count < 2 << 20,
                      let row = try? JSONSerialization.jsonObject(with:data) as? JSON,
                      "ac" + row.str("articleId") == source,
                      let parts = row["parts"] as? [JSON], !parts.isEmpty else { continue }
                raw = parts.compactMap { $0.str("content").blankNil }.joined(separator:"\n")
                clip.sourceKind = "文章"
                clip.title = row.str("title").blankNil ?? clip.title
                clip.author = (row["user"] as? JSON)?.str("name").blankNil ?? clip.author
                clip.publishedText = row.str("createTime").blankNil ?? clip.publishedText
                cover = row.str("coverUrl").blankNil
                break
            }
        default: break
        }
        guard let raw = raw?.blankNil, raw.utf8.count < 2 << 20,
              let body = try SwiftSoup.parseBodyFragment(raw).body() else { return nil }
        try body.select("script,style,noscript,nav,aside,footer,form,iframe,object,embed,svg,template,[hidden],[aria-hidden=true],.advertisement,.related-posts").remove()
        return (body,cover)
    }
}

extension PageAdapter {
    /// Only read JSON published for the exact item. No executable assignments,
    /// media stream addresses, app state, cookies or accounts are copied.
    func publicDetails(_ doc:Document,clip:inout Clip) throws -> (text:String,cover:String?,result:Outcome)? {
        guard let id = clip.sourceID else { return nil }
        func state(_ key:String) throws -> JSON? {
            let candidates = try doc.select("script#"+key+"[type='application/json']")
            guard candidates.size() == 1, let text = try candidates.first()?.html(), text.utf8.count <= 2 << 20 else { return nil }
            return try? JSONSerialization.jsonObject(with:Data(text.utf8)) as? JSON
        }
        switch definition?.id {
        case "tiktok":
            guard let json = try state("__UNIVERSAL_DATA_FOR_REHYDRATION__"),
                  let scope = json["__DEFAULT_SCOPE__"] as? JSON,
                  let video = scope["webapp.video-detail"] as? JSON, video.int("statusCode") == 0,
                  let info = video["itemInfo"] as? JSON, let item = info["itemStruct"] as? JSON,
                  item.str("id") == id, let text = item.str("desc").blankNil,
                  ["secret","privateItem","forFriend","isProhibited","takeDown"].allSatisfy({ item.int($0) == 0 })
            else { return nil }
            let user = item["author"] as? JSON
            clip.title = String(text.prefix(120))
            clip.author = user?.str("nickname").blankNil
            clip.handle = user?.str("uniqueId").blankNil
            if let seconds = item.int("createTime"), seconds > 0 {
                clip.publishedText = ISO8601DateFormatter().string(from:Date(timeIntervalSince1970:Double(seconds)))
            }
            return (text, (item["video"] as? JSON)?.str("cover").blankNil,.saved)
        case "strava":
            guard id.hasPrefix("segments/"), let json = try state("__NEXT_DATA__"),
                  let props = json["props"] as? JSON, let page = props["pageProps"] as? JSON,
                  let segment = page["segment"] as? JSON, "segments/" + segment.str("id") == id,
                  let metadata = segment["metadata"] as? JSON, let title = metadata.str("name").blankNil,
                  let location = segment["startLocation"] as? JSON, let place = location.str("displayLocation").blankNil,
                  let activity = metadata.str("activityType").blankNil else { return nil }
            clip.title = title
            return ("路段类型 · " + activity + "\n\n起点 · " + place,nil,.partial)
        default: return nil
        }
    }
}
