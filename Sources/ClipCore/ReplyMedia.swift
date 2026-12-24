import Foundation

extension PageAdapter {
    func replyImage(_ raw:String?,base:URL?) -> String? {
        guard let raw, let base, Self.forURL(base).name == name,
              let url = URL(string:raw,relativeTo:base)?.absoluteURL,
              url.web, url.port == nil, let host = url.host?.lowercased() else { return nil }
        let allowed:Bool
        switch name {
        case "小红书": allowed = host.hasSuffix(".xhscdn.com")
        case "酷安": allowed = host == "image.coolapk.com"
        case "小黑盒": allowed = host.hasSuffix(".max-c.com")
        default: return nil
        }
        guard allowed || (host == base.host && url.scheme == "https") else { return nil }
        return url.absoluteString
    }
}

extension Clip {
    /// Bind only newly accepted comment images. Existing assets retain their
    /// UUIDs, order and local paths, including when a reply is repeated later.
    mutating func bindReplyPictures() {
        let base = canonical.flatMap { URL(string:$0) }
        var overflow = false
        for index in comments.indices {
            let links = comments[index].pendingPictures ?? []
            comments[index].pendingPictures = nil
            guard comments[index].assets.isEmpty else { continue }
            for link in links {
                let site = PageAdapter.forURL(base)
                guard site.name == platform, let raw = site.replyImage(link,base:base) else { continue }
                let id:UUID
                if let existing = assets.first(where:{ $0.role == .comment && $0.source == raw }) {
                    id = existing.id
                } else {
                    guard assets.count < 176 else { overflow = true; continue }
                    let picture = Asset(role:.comment,order:assets.count,source:raw)
                    id = picture.id
                    assets.append(picture)
                }
                if !comments[index].assets.contains(id) { comments[index].assets.append(id) }
            }
        }
        if overflow { warnings.append("评论图片已达到附件上限，部分图片未保存。") }
    }
}
