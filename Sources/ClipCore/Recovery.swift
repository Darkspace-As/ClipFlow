import Foundation
import Intake

extension Library {
    /// Freeze a complete, validated baseline in the hidden receipt. A requeued
    /// operation survives editing/deleting the old preview and does not overwrite it.
    @discardableResult public func enqueueRepair(_ clip: Clip, kind: RepairKind) throws -> UUID {
        guard kind != .images || !clip.failedPictures.isEmpty else { throw Problem("没有需要重试的失败图片。") }
        guard kind != .comments || clip.original != nil else { throw Problem("缺少可请求的原文地址。") }
        let stored = fm.fileExists(atPath:saved(clip.id).path)
        let files = stored ? saved(clip.id) : draft(clip.id)
        guard stored || fm.fileExists(atPath:files.at("preview.json").path) else { throw Problem("请重新打开资料后再补采。") }
        let receipt = try inbox.start()
        receipt.input.link = clip.original
        receipt.input.repair = kind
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
        if kind == .images {
            let before = result.failedPictures.count
            result = try await downloadPictures(result,to:temp,startingAt:bytes,failedOnly:true)
            let left = result.failedPictures.count
            result.provenance += " · 图片补采 \(before-left)/\(before)"
            return result
        }
        guard options.mode != .none else {
            result.warnings.append("设置中未开启评论。原评论已保留，可开启后重试。")
            return result
        }
        guard let raw = result.original, let address = URL(string:raw), address.web else { throw BundleIO.invalid }
        do {
            let response = try await web.get(PageAdapter.pageRequest(address),image:false)
            let adapter = PageAdapter.forURL(response.finalURL)
            guard adapter.name == result.platform, let html = String(data:response.data,encoding:.utf8) else {
                throw Problem("来源发生变化。")
            }
            let refreshed = try await adapter.parse(html:html,url:response.finalURL,original:raw,
                                                    mode:options.mode,limit:options.limit)
            guard refreshed.identity == result.identity, refreshed.bodyResult != .failed else {
                throw Problem("未能核对当前帖子。")
            }
            let before = result.comments.count
            let merged = Comments.merging(result.comments,with:refreshed.comments)
            result.comments = merged.items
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

    func downloadPictures(_ input: Clip,to folder: URL,startingAt bytes: Int,failedOnly: Bool) async throws -> Clip {
        var c = input, total = bytes
        let types = ["image/jpeg":"jpg","image/png":"png","image/gif":"gif","image/webp":"webp","image/heic":"heic"]
        let page = c.canonical.flatMap { URL(string:$0) }
        for i in c.assets.indices {
            try Task.checkCancellation()
            let asset = c.assets[i]
            guard asset.role.picture, asset.path == nil, !failedOnly || asset.result == .failed,
                  let str = asset.source, let url = URL(string:str) else { continue }
            if total >= 740 << 20 {
                if !failedOnly { c.assets[i].result = .skipped }
                c.assets[i].failure = "归档容量已达上限，请分批保存。"
                continue
            }
            do {
                let fetch = try await web.picture(url,page:page)
                guard let ext = types[fetch.type], fetch.data.count <= 20 << 20, Self.isPicture(fetch.data,ext)
                else { throw Problem("地址未返回可用图片，可重新采集原文以更新链接。") }
                var index = i
                while fm.fileExists(atPath:folder.at("assets/\(index).\(ext)").path) { index += 1 }
                let path = "assets/\(index).\(ext)"
                try fetch.data.write(to:folder.at(path),options:.atomic)
                total += fetch.data.count
                c.assets[i].result = .saved
                c.assets[i].failure = nil
                c.assets[i].path = path
                c.assets[i].type = fetch.type
                c.assets[i].size = fetch.data.count
                c.markdown = c.markdown.replacingOccurrences(of:"](\(str))",with:"](\(path))")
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
        return c
    }
}
