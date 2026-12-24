import Foundation
import Intake
import ClipCore

/// Opt-in manual check of user-selected public HTTPS pages. Never print query strings or page content.
@main struct SamplePages {
    static func main() async throws {
        for address in CommandLine.arguments.dropFirst() {
            guard let url = URL(string:address), url.web, url.scheme == "https" else { continue }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at:dir) }
            let inbox = Inbox(root:dir)
            let id = try inbox.enqueue(address)
            guard let receipt = try inbox.list().first(where:{ $0.id == id }) else { continue }
            let library = Library(inbox:inbox)
            var options = Options()
            options.pictures = false
            options.mode = .visible
            let c = try await library.prepare(receipt,options:options)
            print(url.host ?? "-", c.platform, c.bodyResult.rawValue, c.markdown.count,
                  "id",c.sourceID != nil, "author",c.author != nil, "time",c.publishedText != nil,
                  "uploaded",c.uploadedText != nil,"pictures",c.pictures.count,
                  "comments",c.comments.count,"displayed",c.coverage.total ?? -1)
            let saved = try await library.save(c)
            let recovered = try BundleIO.check(library.saved(saved.id))
            precondition(recovered.original == address)
        }
    }
}
