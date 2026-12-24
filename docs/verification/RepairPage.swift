import Foundation
import ClipCore
import Intake

/// Simulate lost connectivity only on first-pass image requests. The initial
/// page, the retry and all subsequent downloads use the real public client.
private struct ImageOutage: WebClient {
    func get(_ url: URL, image: Bool) async throws -> Fetch {
        guard !image else { throw URLError(.notConnectedToInternet) }
        return try await PublicWeb().get(url,image:false)
    }
}

/// Model an expired URL locally, without editing URLs or submitting forged
/// signatures. The second public page and its rotated URLs are real responses.
private struct ExpiredPictures: WebClient {
    let old: Set<String>
    func get(_ url: URL,image: Bool) async throws -> Fetch {
        let response = try await PublicWeb().get(url,image:image)
        if !image, let html = String(data:response.data,encoding:.utf8) {
            print("previous links still in page",old.filter { html.contains($0) }.count)
        }
        return response
    }
    func picture(_ url: URL,page: URL?) async throws -> Fetch {
        guard !old.contains(url.absoluteString) else { throw URLError(.resourceUnavailable) }
        return try await PublicWeb().picture(url,page:page)
    }
}

@main struct RepairPage {
    static func main() async {
        do { try await verify() }
        catch {
            print((error as? Problem)?.message ?? "验证未完成，请检查网络和测试目录。")
            exit(1)
        }
    }

    static func verify() async throws {
        let args = CommandLine.arguments
        let rotated = args.count == 5 && args[2] == "rotated"
        let fromFile = args.count == 5 && args[2] == "html"
        guard args.count == 5, let kind = RepairKind(rawValue:rotated ? "images" : (fromFile ? "comments" : args[2])),
              let source = URL(string:args[3]), source.web, source.scheme == "https" else {
            throw Problem("需要补采类型、公开 HTTPS 页面及新测试目录。")
        }
        let root = URL(fileURLWithPath:args[4],isDirectory:true)
        let inbox = Inbox(root:root)
        let library = Library(inbox:inbox)
        let archive = root.appendingPathComponent("transfer.zip")
        print("PID",ProcessInfo.processInfo.processIdentifier,args[1],kind.rawValue,source.host ?? "-")
        switch args[1] {
        case "receive":
            try inbox.enqueue(source.absoluteString)
            guard let input = try inbox.list().first else { throw Problem("未收到页面。") }
            var options = Options()
            options.mode = .visible
            let first = kind == .images ? Library(inbox:inbox,web:ImageOutage()) : library
            var clip = try await first.prepare(input,options:options)
            guard clip.bodyResult == .saved else { throw Problem("此时没有可用的公开正文。") }
            clip.personal.notes = "verification"
            let frozen = try await first.save(clip)
            if fromFile {
                let page = try await PublicWeb().get(source,image:false)
                let file = root.appendingPathComponent("sample.html")
                try page.data.write(to:file)
                options.mode = .first
                try await first.enqueueReplyFiles([file],for:frozen,options:options)
                try FileManager.default.removeItem(at:file)
            } else {
                try await first.enqueueRepair(frozen,kind:kind)
            }
            print("baseline",frozen.markdown.count,"saved",frozen.pictures.filter { $0.path != nil }.count,
                  "failed",frozen.failedPictures.count,"comments",frozen.comments.count)
        case "repair":
            guard let job = try inbox.list().first, job.repair == kind,
                  let old = try await library.entries().first else { throw Problem("任务未恢复。") }
            var options = Options()
            options.mode = .first
            let previousImages = Set(old.pictures.filter { $0.role == .image }.compactMap(\.source))
            let service = rotated ? Library(inbox:inbox,web:ExpiredPictures(old:previousImages)) : library
            let preview = try await service.prepare(job,options:options)
            if fromFile {
                precondition(preview.coverage.requests == 0 && preview.coverage.scope.contains("HTML"))
                precondition(!preview.canContinueComments)
                print("HTML only · displayed",preview.coverage.total ?? -1,"max depth",
                      preview.commentRows.map(\.depth).max() ?? 0,"page requests",preview.coverage.requests)
            }
            if rotated {
                let gallery = preview.pictures.filter { $0.role == .image }
                let refreshed = gallery.filter { $0.path != nil && !previousImages.contains($0.source ?? "") }
                print("new URLs saved",refreshed.count,"of",previousImages.count)
                guard !previousImages.isEmpty, refreshed.count == previousImages.count else {
                    throw Problem("来源未轮换全部展示图地址，或新地址未能下载。")
                }
            }
            precondition(preview.id != old.id && preview.item == old.item)
            precondition(preview.assets.prefix(old.assets.count).map(\.id) == old.assets.map(\.id))
            let additions = preview.assets.dropFirst(old.assets.count)
            precondition(additions.allSatisfy { $0.role == .comment && kind == .comments })
            for attachment in additions {
                precondition(preview.comments.contains { $0.assets.contains(attachment.id) })
            }
            precondition(preview.personal.notes == old.personal.notes)
            if kind == .images { precondition(preview.failedPictures.count < old.failedPictures.count) }
            if kind == .comments {
                precondition(preview.comments.count > old.comments.count && preview.markdown == old.markdown)
                precondition(preview.assets.prefix(old.assets.count).map(\.path) == old.assets.map(\.path))
            }
            let saved = try await library.save(preview)
            let previous = try BundleIO.check(library.saved(old.id))
            precondition(previous.markdown == old.markdown && previous.comments.map(\.id) == old.comments.map(\.id))
            precondition(previous.assets.map(\.path) == old.assets.map(\.path))
            let zip = try await library.export(saved,zipped:true)
            defer { try? FileManager.default.removeItem(at:zip.deletingLastPathComponent()) }
            try FileManager.default.copyItem(at:zip,to:archive)
            print("old snapshot intact",saved.pictures.filter { $0.path != nil }.count,"images saved",
                  saved.comments.count,"comments",saved.comments.filter { $0.parent != nil }.count,"replies")
        case "restore":
            let clean = Library(inbox:Inbox(root:root.appendingPathComponent("clean")))
            let restored = try await clean.restore(archive)
            let verified = try BundleIO.check(clean.saved(restored.id))
            let saved = try BundleIO.check(library.saved(verified.id))
            precondition(verified.markdown == saved.markdown && verified.personal.notes == "verification")
            precondition(verified.assets.map(\.path) == saved.assets.map(\.path))
            precondition(verified.comments.map(\.parent) == saved.comments.map(\.parent))
            precondition(verified.comments.map(\.assets) == saved.comments.map(\.assets))
            print("linked comment pictures",verified.assets.filter { $0.role == .comment && $0.path != nil }.count)
            print("PASS · ZIP, files, comments, notes")
        default: throw Problem("未知步骤。")
        }
    }
}
