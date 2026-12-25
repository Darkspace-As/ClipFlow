import Foundation
import Intake
import ClipCore

@main struct RestartProbe {
    static func main() async throws {
        let dir = URL(fileURLWithPath:CommandLine.arguments[1])
        let inbox = Inbox(root:dir.appendingPathComponent("original"))
        let source = Library(inbox:inbox)
        let restored = Library(inbox:Inbox(root:dir.appendingPathComponent("restored")))
        let zip = dir.appendingPathComponent("article.zip")
        let batch = dir.appendingPathComponent("library.zip")
        let step = CommandLine.arguments[2]
        print("Process",ProcessInfo.processInfo.processIdentifier,step)
        switch step {
        case "receive":
            let pasted = "https://www.w3.org/Provider/Style/URI.html"
            let links = Inbox.links(pasted)
            precondition(links.count == 1)
            try inbox.enqueue(pasted,link:links[0])
        case "preview":
            let c = try await source.processReceipt(inbox.list()[0],options:Options())
            print(c.title,c.summary,c.markdown.count)
            precondition(c.markdown.count > 5000 && c.assets.contains { $0.path != nil })
        case "save":
            let c = try await source.preview(inbox.list()[0].id)!
            try await source.save(c)
        case "search":
            let hits = try await source.entries().filter { $0.matches("URIs") }
            precondition(hits.count == 1)
            let c = try BundleIO.check(source.saved(hits[0].id))
            precondition(c.markdown.count > 5000 && c.markdown == hits[0].markdown)
            precondition(c.assets.contains { $0.path != nil })
            print("Read from disk",c.markdown.count,c.summary)
        case "export":
            var c = try await source.entries()[0]
            c.personal.notes = "测试笔记"
            try await source.annotate(c)
            let tmp = try await source.export(c,zipped:true)
            try FileManager.default.copyItem(at:tmp,to:zip)
            try FileManager.default.removeItem(at:tmp.deletingLastPathComponent())
            _ = try await source.restoreExport(zip)
            let collection = try await source.batchExport([c],organized:true)
            try FileManager.default.moveItem(at:collection,to:batch)
            try FileManager.default.removeItem(at:collection.deletingLastPathComponent())
        case "restore":
            let prior = try await restored.entries()
            precondition(prior.isEmpty)
            let receipt = try restored.inbox.start()
            try receipt.copy(batch)
            let id = try receipt.commit()
            try FileManager.default.removeItem(at:batch)
            let importer = Library(inbox:restored.inbox)
            let inboxState = try await importer.captureQueue()
            precondition(inboxState.inputs.count == 1 && inboxState.inputs[0].isSharedArchive)
            let imported = try await importer.restoreSharedArchive(id)
            precondition(imported.added == 1)
            let repeated = try await restored.restoreExport(zip)
            precondition(repeated.existing == 1 && repeated.added == 0)
            let pending = try await restored.captureQueue()
            precondition(pending.inputs.isEmpty)
            // This is the fresh disposable test library. Never change the source.
            let copy = try await restored.entries()[0]
            guard let path = copy.assets.compactMap(\.path).first else { fatalError("missing fixture image") }
            try FileManager.default.removeItem(at:restored.saved(copy.id).appendingPathComponent(path))
            let count = try await restored.restoreMissingAssets(copy.id,from:zip)
            precondition(count == 1)
            print("Repaired one missing attachment from the single ZIP")
            try FileManager.default.removeItem(at:zip)
        default:
            let items = try await restored.entries()
            precondition(items.count == 1)
            let c = items[0]
            precondition(c.personal.notes == "测试笔记" && c.matches("URIs") && c.markdown.count > 5000)
            print(c.title,c.summary,c.markdown.count,c.personal.notes)
            let check = try await restored.verifyOffline(c.id)
            let reading = try await ReadingDocument.layout(c.displayBody)
            precondition(check.hasBody && check.files > 0 && check.bytes > 0 && !reading.blocks.isEmpty)
            print("Offline verification", check.files, "files", check.bytes, "bytes", check.unavailable, "unavailable")
            let saved = try BundleIO.check(restored.saved(c.id))
            let original = try BundleIO.check(source.saved(c.id))
            precondition(saved.markdown == original.markdown)
            precondition(saved.assets.map(\.path) == original.assets.map(\.path))
            for asset in saved.assets {
                guard let path = asset.path else { continue }
                let bytes = try Data(contentsOf:restored.saved(c.id).appendingPathComponent(path))
                let before = try Data(contentsOf:source.saved(c.id).appendingPathComponent(path))
                precondition(!bytes.isEmpty && bytes == before)
            }
            print("PASS · search, indexed ZIP, single ZIP dedup, new library, Markdown and local attachment bytes")
        }
    }
}
