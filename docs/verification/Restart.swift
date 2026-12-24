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
        let step = CommandLine.arguments[2]
        print("Process",ProcessInfo.processInfo.processIdentifier,step)
        switch step {
        case "receive":
            try inbox.enqueue("https://www.w3.org/Provider/Style/URI.html")
        case "preview":
            let c = try await source.prepare(inbox.list()[0])
            print(c.title,c.summary,c.markdown.count)
            precondition(c.markdown.count > 5000 && c.assets.contains { $0.path != nil })
        case "save":
            let c = try await source.preview(inbox.list()[0].id)!
            try await source.save(c)
        case "export":
            var c = try await source.entries()[0]
            c.personal.notes = "测试笔记"
            try await source.annotate(c)
            let tmp = try await source.export(c,zipped:true)
            try FileManager.default.copyItem(at:tmp,to:zip)
            try FileManager.default.removeItem(at:tmp.deletingLastPathComponent())
            _ = try await source.restore(zip)
        case "restore":
            _ = try await restored.restore(zip)
        default:
            let items = try await restored.entries()
            let c = items[0]
            precondition(c.personal.notes == "测试笔记" && c.matches("URIs") && c.markdown.count > 5000)
            print(c.title,c.summary,c.markdown.count,c.personal.notes)
            _ = try BundleIO.check(restored.saved(c.id))
        }
    }
}
