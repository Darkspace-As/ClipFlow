import Foundation
import Intake

extension Library {
    /// Freeze a complete, validated baseline in the hidden receipt. A requeued
    /// operation survives editing/deleting the old preview and does not overwrite it.
    @discardableResult public func enqueueRepair(_ clip: Clip, kind: RepairKind, page: RenderedPage? = nil, replies:VisibleReplies? = nil) throws -> UUID {
        guard kind != .images || !clip.failedPictures.isEmpty else { throw Problem("没有需要重试的失败图片。") }
        guard kind != .comments || clip.original != nil else { throw Problem("缺少可请求的原文地址。") }
        guard kind != .moreComments || clip.canContinueComments else { throw Problem("缺少可继续的公开分页链接，请重新补采。") }
        if let page {
            try page.validate(for:clip)
            guard clip.sourceID != nil, page.html.utf8.count <= 5 << 20 else {
                throw Problem("缺少原帖编号或页面过大，请单独提取正文。")
            }
        }
        if let replies {
            guard kind == .comments, replies.identity == clip.identity, replies.count > 0 else {
                throw Problem("请先添加本帖评论。")
            }
        }
        let stored = fm.fileExists(atPath:saved(clip.id).path)
        let files = stored ? saved(clip.id) : draft(clip.id)
        guard stored || fm.fileExists(atPath:files.at("preview.json").path) else { throw Problem("请重新打开资料后再补采。") }
        let receipt = try inbox.start()
        receipt.input.link = clip.original
        receipt.input.repair = kind
        receipt.input.visibleReplies = try replies.map { try JSONEncoder().encode($0) }
        receipt.input.html = page?.html
        receipt.input.renderedURL = page?.url.absoluteString
        receipt.input.text = (kind == .images ? "重试图片 · " : "补采评论 · ") + clip.title
        return try receipt.commit { target in try BundleIO.write(clip,files:files,to:target) }
    }

    func repairSnapshot(_ input:Input, kind:RepairKind, options:Options, to temp:URL) async throws -> Clip {
        let base = inbox.folder(input.id).at("baseline")
        var result = try BundleIO.check(base)
        result.id = input.id
        result.captured = Date()
        var bytes = 0
        for asset in result.assets {
            try Task.checkCancellation()
            if let path = asset.path {
                try fm.copyItem(at:base.at(path),to:temp.at(path))
                bytes += asset.size ?? 0
            }
        }
        func readPost(_ mode:CommentMode) async throws -> Clip {
            guard let raw = result.original, let address = URL(string:raw), address.web else { throw BundleIO.invalid }
            let page: RenderedPage
            if let html = input.html, let url = input.renderedURL.flatMap({ URL(string:$0) }) {
                page = RenderedPage(url:url,html:html,selection:nil)
                try page.validate(for:result)
            } else {
                let response = try await web.get(PageAdapter.pageRequest(address),image:false)
                guard let html = WebAccess.decode(response.data) else { throw BundleIO.invalid }
                page = RenderedPage(url:response.finalURL,html:html,selection:nil)
            }
            let adapter = PageAdapter.forURL(page.url)
            guard adapter.name == result.platform,
                  !adapter.domestic || (result.sourceID != nil && adapter.contentID(page.url) == result.sourceID)
            else { throw Problem("来源或帖子编号发生变化。") }
            var settings = options
            settings.mode = mode
            let refreshed = try await parsePage(page,original:raw,options:settings,network:input.html == nil && kind != .images,
                                                prior:Set(result.comments.map(\.id)))
            guard refreshed.identity == result.identity, refreshed.bodyResult != .failed else {
                throw Problem("未能核对当前帖子。")
            }
            return refreshed
        }

        if kind == .images {
            let before = result.failedPictures.count
            if input.html == nil {
                result = try await downloadPictures(result,to:temp,startingAt:bytes,failedOnly:true)
            }
            if !result.failedPictures.isEmpty, result.sourceID != nil,
               ["小红书","酷安","小黑盒","抖音"].contains(result.platform) {
                do {
                    let includeReplyImages = options.mode != .none && result.failedPictures.contains { $0.role == .comment }
                    var page = try await readPost(includeReplyImages ? options.mode : .none)
                    if includeReplyImages {
                        let ids = Set(result.comments.map(\.id))
                        page.comments.removeAll { !ids.contains($0.id) }
                        page.bindReplyPictures()
                    }
                    let updates = result.replacementURLs(from:page)
                    if !updates.isEmpty {
                        let used = result.assets.reduce(0) { $0 + ($1.size ?? 0) }
                        result = try await downloadPictures(result,to:temp,startingAt:used,failedOnly:true,replacements:updates)
                    }
                    if !result.failedPictures.isEmpty {
                        result.warnings.append("部分图片仍失效或无法唯一对应，请在原网页展开图片后重试。")
                    }
                } catch {
                    try Task.checkCancellation()
                    result.warnings.append("未能核对原帖图片，已保留原有附件。请打开原网页后补采。")
                }
            }
            let left = result.failedPictures.count
            result.provenance += " · 图片补采 \(before-left)/\(before)"
            return result
        }
        guard options.mode != .none else {
            result.warnings.append("设置中未开启评论。原评论已保留，可开启后重试。")
            return result
        }
        do {
            let refreshed: Clip
            if kind == .moreComments {
                guard options.mode != .visible else {
                    result.warnings.append("当前设置只取可见评论，未继续翻页。")
                    return result
                }
                refreshed = try await resumeComments(result,options:options)
            } else if let data = input.visibleReplies {
                let batch = try JSONDecoder().decode(VisibleReplies.self,from:data)
                guard batch.identity == result.identity, batch.count > 0 else { throw BundleIO.invalid }
                if batch.embeddedMode != nil, options.mode == .visible {
                    result.warnings.append("设置已改为只取可见评论，未导入网页附带的评论。请恢复原设置后重试。")
                    return result
                }
                var slice = Clip()
                let selected = Comments.selecting(batch.items,prior:Set(result.comments.map(\.id)),limit:options.limit)
                slice.comments = selected.items
                let scope = batch.imported == true ? "用户导入的 \(batch.pages) 份同帖 HTML" : "用户选取的 \(batch.pages) 个已加载页面"
                let reason = batch.hasMore == true ? "来源还有更多，仅导入所选页面" : "仅用户选取的页面"
                slice.coverage = Coverage(mode:batch.embeddedMode ?? .visible,limit:options.limit,requests:0,
                                          fetched:slice.comments.count,total:batch.displayed,cursor:result.coverage.cursor,
                                          scope:scope,stop:selected.additions >= options.limit ? "达到条数上限" : reason)
                refreshed = slice
            } else {
                refreshed = try await readPost(options.mode)
            }
            let before = result.comments.count
            let merged = Comments.merging(result.comments,with:refreshed.comments)
            result.comments = merged.items
            let previousAssets = result.assets.count
            result.bindReplyPictures()
            if result.assets.count > previousAssets {
                if options.pictures {
                    result = try await downloadPictures(result,to:temp,startingAt:bytes,failedOnly:false,from:previousAssets)
                } else {
                    for i in previousAssets..<result.assets.count { result.assets[i].result = .skipped }
                }
            }
            let oldTotal = result.coverage.total
            result.coverage = refreshed.coverage
            result.coverage.fetched = result.comments.count
            result.coverage.total = refreshed.coverage.total ?? oldTotal
            result.coverage.scope = "保留原有 \(before) 条 · " + refreshed.coverage.scope
            result.coverage.sort = "原有顺序，新评论按页面顺序追加"
            result.provenance += " · 新增评论 \(result.comments.count - before) 条"
            if merged.detached { result.warnings.append("部分回复关系异常，已保留内容并解除无效关联。") }
        } catch {
            try Task.checkCancellation()
            result.warnings.append("评论补采失败，已保留原版本的正文和评论。请检查网络或从已打开的页面补采。")
        }
        return result
    }

    func downloadPictures(_ input: Clip,to folder: URL,startingAt bytes: Int,failedOnly: Bool, replacements: [UUID:String]? = nil,from first:Int = 0) async throws -> Clip {
        var c = input, total = bytes
        var local = [String:String]()
        let types = ["image/jpeg":"jpg","image/png":"png","image/gif":"gif","image/webp":"webp",
                     "image/heic":"heic","image/avif":"avif","image/svg+xml":"svg"]
        let page = c.canonical.flatMap { URL(string:$0) }
        // Keep a long gallery from holding the entire inbox behind slow URLs.
        // Each network fetch also has an independent resource deadline.
        let deadline = ContinuousClock.now.advanced(by:.seconds(90))
        for i in c.assets.indices where i >= first {
            try Task.checkCancellation()
            let asset = c.assets[i]
            guard asset.role.picture, asset.path == nil, !failedOnly || asset.result == .failed,
                  let str = asset.source, replacements == nil || replacements?[asset.id] != nil,
                  let url = URL(string:replacements?[asset.id] ?? str) else { continue }
            if ContinuousClock.now >= deadline {
                c.assets[i].result = .failed
                c.assets[i].failure = "本次图片下载已超时，请在预览或阅读页重试剩余图片。"
                continue
            }
            if total >= 740 << 20 {
                if !failedOnly { c.assets[i].result = .skipped }
                c.assets[i].failure = "归档容量已达上限，请分批保存。"
                continue
            }
            do {
                let fetch = try await web.picture(url,page:page)
                guard let ext = types[fetch.type], fetch.data.count <= 20 << 20, Self.isPicture(fetch.data,ext) else {
                    c.assets[i].result = .failed
                    c.assets[i].failure = fetch.type == "image/svg+xml"
                        ? "此矢量图超出静态图形支持范围，已保留来源链接。"
                        : "地址未返回可用图片，可重新采集原文以更新链接。"
                    continue
                }
                var index = i
                while fm.fileExists(atPath:folder.at("assets/\(index).\(ext)").path) { index += 1 }
                let path = "assets/\(index).\(ext)"
                try fetch.data.write(to:folder.at(path),options:.atomic)
                total += fetch.data.count
                c.assets[i].source = url.absoluteString
                c.assets[i].result = .saved
                c.assets[i].failure = nil
                c.assets[i].path = path
                c.assets[i].type = fetch.type
                c.assets[i].size = fetch.data.count
                if asset.role != .comment, local[str] == nil || asset.role == .image {
                    local[str] = path
                }
            } catch {
                try Task.checkCancellation()
                c.assets[i].result = .failed
                if (error as NSError).code == NSFileWriteOutOfSpaceError {
                    c.assets[i].failure = "本机空间不足，请释放空间后重试。"
                } else if error is URLError {
                    c.assets[i].failure = "网络请求未完成，请联网后重试。"
                } else {
                    c.assets[i].failure = "未取得可用图片，请重试或重新采集以更新链接。"
                }
            }
        }
        c.markdown = ReadingDocument.localizeImages(c.markdown,paths:local)
        return c
    }
}

extension Clip {
    /// Compare identities only. Always fetch the exact URL published by the page,
    /// including any new signature, and keep the original until bytes are saved.
    func replacementURLs(from page: Clip) -> [UUID:String] {
        guard sourceID != nil, identity == page.identity else { return [:] }
        func key(_ asset: Asset) -> String? {
            guard let raw = asset.source, let url = URL(string:raw), url.web, url.port == nil,
                  var parts = URLComponents(url:url,resolvingAgainstBaseURL:false),
                  let host = url.host?.lowercased(), !url.lastPathComponent.isEmpty else { return nil }
            // Mobile note URLs include an expiring prefix. The filename is the
            // note imageList fileId plus rendition. Keep the rendition distinct.
            if platform == "小红书", host.hasSuffix(".xhscdn.com"), asset.role == .image,
               url.lastPathComponent.wholeMatch(of:#/[a-zA-Z0-9_-]{32,128}![a-zA-Z0-9_-]+/#) != nil {
                parts.host = "xhscdn.com"
                parts.path = "/" + url.lastPathComponent
            }
            let signed: Set<String> = ["expires","signature","token","auth_key","ossaccesskeyid","wssecret","wstime"]
            let rest = (parts.queryItems ?? []).filter { !signed.contains($0.name.lowercased()) }
            parts.queryItems = rest.isEmpty ? nil : rest
            parts.fragment = nil
            return parts.string.map { asset.role.rawValue + "|" + $0 }
        }
        let original = pictures.compactMap(key)
        var changes: [UUID:String] = [:]
        for asset in failedPictures {
            guard let id = key(asset), original.filter({ $0 == id }).count == 1 else { continue }
            let matches = page.pictures.filter { key($0) == id }
            guard matches.count == 1, let fresh = matches.first, let link = fresh.source, link != asset.source else { continue }
            if asset.role == .comment {
                // A path may be reused by another reply. Rebind only if every
                // reference in the stored archive can be confirmed on this page.
                let owners = Set(comments.filter { $0.assets.contains(asset.id) }.map(\.id))
                let refreshed = Set(page.comments.filter { $0.assets.contains(fresh.id) }.map(\.id))
                guard !owners.isEmpty, owners.isSubset(of:refreshed) else { continue }
            }
            changes[asset.id] = link
        }
        return changes
    }
}
