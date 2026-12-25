import Foundation
@testable import ClipCore
import Intake

// Only run on the public examples in samples/*.tsv. Never emit page text, tokens or redirect URLs.
private final class Probe: WebClient {
    var transport = "none"
    func get(_ url:URL, image:Bool) async throws -> Fetch {
        do {
            let reply = try await PublicWeb().get(url,image:image)
            if !image {
                let method = reply.finalURL.host == "stackoverflow.com" ? "api" : "oembed"
                transport = reply.type == "application/json" ? method : "html"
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
        try await PublicWeb().picture(url,page:page)
    }
}

@main struct Breadth {
    static func require(_ condition:Bool) throws {
        if !condition { throw Problem("校验失败") }
    }
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 4, let number = Int(args[1]), let url = URL(string:args[2]), url.scheme == "https",
              let platform = PlatformRegistry.match(url), platform.number == number else { exit(2) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:dir) }
        let inbox = Inbox(root:dir)
        let env = ProcessInfo.processInfo.environment
        let probe = Probe()
        let receipt = try inbox.start()
        receipt.input.text = "「" + args[2] + "」"
        receipt.input.link = Inbox.links(receipt.input.text).first
        if let path = env["CLIPFLOW_HTML_FILE"] {
            let data = try Data(contentsOf:URL(fileURLWithPath:path))
            if path.hasSuffix(".json") {
                guard let card = EmbedCard.decode(data,source:url) else { exit(4) }
                receipt.input.html = String(decoding:card.data,as:UTF8.self)
                probe.transport = number == 103 ? "offline-api" : "offline-oembed"
            } else {
                guard let html = WebAccess.decode(data) else { exit(4) }
                receipt.input.html = html
                probe.transport = env["CLIPFLOW_RENDERED"] == "1" ? "rendered" : "offline"
            }
        }
        let id = try receipt.commit()
        guard let incoming = try inbox.list().first, incoming.id == id, incoming.link == args[2] else { exit(3) }
        var options = Options()
        options.pictures = env["CLIPFLOW_IMAGES"] == "1"
        options.mode = .first
        options.commentPageBudget = 1
        let lib = Library(inbox:inbox,web:probe)
        let c = try await lib.prepare(incoming,options:options)
        let preview = try await lib.preview(id)
        try require(preview?.markdown == c.markdown && c.platformID == platform.id && c.original == args[2])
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
        try require(checked.sourceID == c.sourceID && checked.platformID == c.platformID && checked.category == c.category)
        try require(checked.markdown == c.markdown && checked.author == c.author && checked.publishedText == c.publishedText)
        try require(md.contains(c.title) && (c.markdown.isEmpty || md.contains(c.markdown)))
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
        let art = c.assets.filter { [.image,.cover,.thumbnail].contains($0.role) }
        let report:[String:Any] = [
            "number":number,"platform":platform.id,"transport":probe.transport,"kind":c.category,
            "title":hit(c.title),"body":hit(c.markdown),"length":c.markdown.count,"result":c.bodyResult.rawValue,
            "author":c.author != nil,"time":c.publishedText != nil,"id":c.sourceID != nil,
            "images":art.count,"saved":art.filter { $0.path != nil }.count,"attempted":options.pictures,
            "video":c.assets.contains { $0.role == .video },"comments":c.comments.count,"zip":true
        ]
        print(String(decoding:try JSONSerialization.data(withJSONObject:report,options:.sortedKeys),as:UTF8.self))
    }
}
