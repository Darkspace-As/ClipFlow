import Foundation
import Intake
import ClipCore

/// Opt-in manual check of user-selected public HTTPS pages. Never print query strings or page content.
@main struct SamplePages {
    static func main() async {
        do { try await verify() }
        catch {
            let failure = error as NSError
            print("验证未完成",failure.domain,failure.code)
            exit(1)
        }
    }

    private static func verify() async throws {
        let local = ProcessInfo.processInfo.environment["CLIPFLOW_HTML_FILE"]
        if let local {
            guard CommandLine.arguments.count == 2, FileManager.default.isReadableFile(atPath:local) else {
                print("请提供可读的页面文件与一个公开来源地址。")
                exit(2)
            }
        }
        for address in CommandLine.arguments.dropFirst() {
            guard let url = URL(string:address), url.web, url.scheme == "https" else { continue }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at:dir) }
            let inbox = Inbox(root:dir)
            let incoming = try inbox.start()
            incoming.input.link = address
            if let local { incoming.input.html = try String(contentsOfFile:local,encoding:.utf8) }
            let id = try incoming.commit()
            guard let receipt = try inbox.list().first(where:{ $0.id == id }) else { continue }
            let library = Library(inbox:inbox)
            var options = Options()
            let imageFlag = local == nil ? "CLIPFLOW_IMAGES" : "CLIPFLOW_HTML_IMAGES"
            options.pictures = ProcessInfo.processInfo.environment[imageFlag] == "1"
            options.mode = ProcessInfo.processInfo.environment["CLIPFLOW_COMMENTS"] == "first" ? .first : .visible
            let c = try await library.prepare(receipt,options:options)
            print(url.host ?? "-", c.platform, c.bodyResult.rawValue, c.markdown.count,
                  "id",c.sourceID != nil, "author",c.author != nil, "time",c.publishedText != nil,
                  "uploaded",c.uploadedText != nil,"pictures",c.pictures.count,
                  "date",c.published != nil,"gallery",c.assets.filter { $0.role == .image }.count,
                  "saved",c.pictures.filter { $0.result == .saved }.count,
                  "gallerySaved",c.assets.filter { $0.role == .image && $0.result == .saved }.count,
                  "missing",c.pictures.filter { $0.result == .failed }.map { $0.role.rawValue },
                  "comments",c.comments.count,"replies",c.comments.filter { $0.parent != nil }.count,
                  "displayed",c.coverage.total ?? -1)
            print("comment images",c.assets.filter { $0.role == .comment && $0.path != nil }.count,
                  "bound",c.comments.filter { !$0.assets.isEmpty }.count,"maxDepth",c.commentRows.map(\.depth).max() ?? 0,
                  "pageRequests",c.coverage.requests,"continuation",c.canContinueComments)
            let saved = try await library.save(c)
            let recovered = try BundleIO.check(library.saved(saved.id))
            precondition(recovered.original == address && recovered.markdown == c.markdown)
            let zip = try await library.export(saved,zipped:true)
            defer { try? FileManager.default.removeItem(at:zip.deletingLastPathComponent()) }
            let clean = Library(inbox:Inbox(root:dir.appendingPathComponent("restored")))
            let copy = try await clean.restore(zip)
            let checked = try BundleIO.check(clean.saved(copy.id))
            precondition(checked.sourceID == c.sourceID && checked.markdown == c.markdown)
            if local != nil, let path = ProcessInfo.processInfo.environment["CLIPFLOW_BODY_CHECK"] {
                // Independent visible text fragments, one per line, in reading
                // order. Match each only once in the restored Markdown.
                func letters(_ text:String) -> String {
                    String(text.precomposedStringWithCanonicalMapping.unicodeScalars.filter(CharacterSet.alphanumerics.contains))
                }
                let sample = try String(contentsOfFile:path,encoding:.utf8)
                let parts = sample.components(separatedBy:.newlines).map(letters).filter { !$0.isEmpty }
                var remaining = letters(checked.markdown)[...]
                var missing: [Int] = []
                for (index,part) in parts.enumerated() {
                    guard let match = remaining.range(of:part) else { missing.append(index + 1); continue }
                    remaining = remaining[match.upperBound...]
                }
                print("body fragments",parts.count,"missing or out of order",missing.prefix(12))
                guard !parts.isEmpty, missing.isEmpty else { exit(3) }
            }
            precondition(checked.assets.map(\.id) == c.assets.map(\.id))
            precondition(checked.comments.map(\.id) == c.comments.map(\.id))
            precondition(checked.comments.map(\.assets) == c.comments.map(\.assets))
            precondition(checked.commentRows.map(\.depth) == c.commentRows.map(\.depth))
            let md = try String(contentsOf:clean.saved(copy.id).appendingPathComponent("comments.md"),encoding:.utf8)
            for asset in checked.assets where asset.role == .comment && asset.path != nil {
                precondition(md.contains("](\(asset.path!))") && checked.comments.contains { $0.assets.contains(asset.id) })
            }
            precondition(checked.comments.map(\.parent) == c.comments.map(\.parent))
            precondition(checked.comments.map(\.content) == c.comments.map(\.content))
            precondition(checked.assets.map(\.role) == c.assets.map(\.role))
            precondition(checked.assets.map(\.path) == c.assets.map(\.path))
            precondition(checked.author == c.author && checked.publishedText == c.publishedText)
            for item in checked.assets {
                guard let path = item.path else { continue }
                let original = try Data(contentsOf:library.saved(saved.id).appendingPathComponent(path),options:.mappedIfSafe)
                let restored = try Data(contentsOf:clean.saved(copy.id).appendingPathComponent(path),options:.mappedIfSafe)
                precondition(!original.isEmpty && original == restored)
            }
            print("ZIP restore OK",checked.adapter)
        }
    }
}
