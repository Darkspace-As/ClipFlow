#!/usr/bin/env bash
# Linux Swift 6, no Apple SDK. Exercise the production method with a Sendable fake provider.
set -euo pipefail
ulimit -c 0
scratch=$(mktemp -d)
trap 'rm -f "$scratch"/Intake.* "$scratch/libIntake.so" "$scratch/Transfer.swift" "$scratch/check"; rmdir "$scratch"' EXIT
flags=(-swift-version 6 -strict-concurrency=complete -warnings-as-errors -parse-as-library)
swiftc "${flags[@]}" -module-name Intake -emit-module -emit-module-path "$scratch/Intake.swiftmodule" \
    -emit-library -o "$scratch/libIntake.so" Sources/Intake/*.swift
cat > "$scratch/Transfer.swift" <<'SWIFT'
import Foundation
import Intake

let NSExtensionJavaScriptPreprocessingResultsKey = "test"
extension URL {
    func startAccessingSecurityScopedResource() -> Bool { true }
    func stopAccessingSecurityScopedResource() {}
}
struct UTType:Equatable {
    var identifier = "public.plain-text"
    init(identifier:String = "public.plain-text") { self.identifier = identifier }
    init?(_ id:String) { self.identifier = id }
    var preferredFilenameExtension:String? { self == .plainText ? "txt" : nil }
    static let url = Self(identifier:"public.url")
    static let fileURL = Self(identifier:"public.file-url")
    static let propertyList = Self(identifier:"com.apple.property-list")
    static let plainText = Self()
    static let image = Self(identifier:"public.image")
    static let movie = Self(identifier:"public.movie")
    static let pdf = Self(identifier:"com.adobe.pdf")
    static let html = Self(identifier:"public.html")
    static let zip = Self(identifier:"public.zip-archive")
    func conforms(to type:Self) -> Bool {
        self == type || (self == .fileURL && type == .url) || (identifier == "public.jpeg" && type == .image)
    }
}
struct NSItemProvider {
    let source: URL?
    var neverReturns = false
    var registeredTypeIdentifiers = ["public.url"]
    var expiredURL = false
    var suggestedName:String?
    var pageError:CocoaError.Code?
    func hasItemConformingToTypeIdentifier(_ name:String) -> Bool { registeredTypeIdentifiers.contains(name) }
    let finished = DispatchGroup()
    func loadItem(forTypeIdentifier type:String, options: [AnyHashable:Any]?,
                  completionHandler:@escaping @Sendable (NSSecureCoding?,Error?) -> Void) {
        if neverReturns { return }
        DispatchQueue.global().async(group:finished) { [source] in
            if expiredURL && type == UTType.fileURL.identifier {
                completionHandler(nil,CocoaError(.fileReadNoSuchFile))
            } else if type == UTType.propertyList.identifier {
                if let pageError { completionHandler(nil,CocoaError(pageError)); return }
                let result = ["url":"https://example.org/post","html":"<p>原文</p>","selection":"选区"]
                completionHandler([NSExtensionJavaScriptPreprocessingResultsKey:result] as NSDictionary,nil)
            } else if type == UTType.url.identifier, let source {
                completionHandler(source.absoluteString.data(using:.utf8)! as NSData,nil)
            } else if let source {
                completionHandler(source as NSURL,nil)
                try! FileManager.default.removeItem(at:source)
            } else { completionHandler(nil,Problem("缺失")) }
        }
    }
    func loadFileRepresentation(forTypeIdentifier: String,
            completionHandler: @escaping @Sendable (URL?, Error?) -> Void) -> Progress {
        DispatchQueue.global().async(group:finished) { [source] in
            completionHandler(source,source == nil ? Problem("失效") : nil)
            if let source { try! FileManager.default.removeItem(at:source) }
        }
        return Progress(totalUnitCount:1)
    }
}
SWIFT
sed -n '/^private struct SharedPage:/,/^}$/p; /^private final class ProviderRequest/,/^}$/p' Share/ShareViewController.swift >> "$scratch/Transfer.swift"
cat >> "$scratch/Transfer.swift" <<'SWIFT'
@main @MainActor struct Transfer {
SWIFT
# Keep the exact callback body under test, including its capture list and isolation.
sed -n '/^    private func receive(/,/^    @objc private func cancel()/ { /@objc private func cancel()/!p; }' Share/ShareViewController.swift >> "$scratch/Transfer.swift"
cat >> "$scratch/Transfer.swift" <<'SWIFT'
    static func main() async throws {
        let transfer = Transfer()
        precondition(sharedString(Data("分享文字".utf8)) == "分享文字")
        precondition(sharedURL(Data("https://example.org/a".utf8))?.path == "/a")
        let preview = NSItemProvider(source:URL(string:"https://example.org/work"),registeredTypeIdentifiers:["public.url","public.jpeg"])
        let main = try await transfer.webLink(preview)
        precondition(main?.path == "/work")
        let alternative = NSItemProvider(source:nil,registeredTypeIdentifiers:["public.url","public.jpeg"])
        let fallback = try await transfer.webLink(alternative)
        precondition(fallback == nil)
        let stalled = Task { @MainActor in
            try await transfer.webPage(NSItemProvider(source:nil,neverReturns:true))
        }
        try await Task.sleep(for:.milliseconds(20))
        stalled.cancel()
        do { _ = try await stalled.value; fatalError("stalled provider accepted") } catch is CancellationError {}
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let inbox = Inbox(root:root)
        do {
            let staged = try inbox.start()
            let badPage = NSItemProvider(source:URL(string:"https://example.org/recovered"),
                registeredTypeIdentifiers:["com.apple.property-list","public.url"],pageError:.fileReadUnknown)
            _ = try await transfer.receive(badPage,into:staged)
            precondition(staged.input.link == "https://example.org/recovered" && staged.input.html == nil)
            var cancelled = badPage
            cancelled.pageError = .userCancelled
            do {
                _ = try await transfer.receive(cancelled,into:staged)
                fatalError("cancelled page fell back to URL")
            } catch is CancellationError {}
        }
        do {
            let staged = try inbox.start()
            _ = try await transfer.receive(preview,into:staged)
            precondition(staged.input.link == "https://example.org/work" && staged.input.files.isEmpty)
            let file = root.appendingPathComponent("lease.tmp")
            try Data([137,80,78,71,13,10,26,10]).write(to:file)
            let alternate = NSItemProvider(source:file,registeredTypeIdentifiers:["public.file-url","public.image"],expiredURL:true,suggestedName:"示例.png")
            _ = try await transfer.receive(alternate,into:staged)
            alternate.finished.wait()
            precondition(staged.input.files == ["0.png"] && !FileManager.default.fileExists(atPath:file.path))
            try Data("![示例](示例.png)".utf8).write(to:file)
            let doc = NSItemProvider(source:file,registeredTypeIdentifiers:["public.plain-text"],suggestedName:"笔记.md")
            _ = try await transfer.receive(doc,into:staged)
            doc.finished.wait()
            let quote = "文档引用 https://example.org/quoted"
            try staged.appendShareText(quote)
            try staged.appendShareText(quote)
            let committed = try staged.commitShare()
            let items = try inbox.list()
            precondition(items.count == 1 && items.first?.text == quote)
            let names = try inbox.load(committed).fileNames
            precondition(names == ["0.png":"示例.png","1.md":"笔记.md"])
            try FileManager.default.removeItem(at:inbox.folder(committed))
        }
        let receipt = try inbox.start()
        do {
            try await transfer.copy(NSItemProvider(source:nil),UTType(),receipt)
            fatalError("a missing file was accepted")
        } catch let error as Problem { precondition(error.message == "失效") }
        for i in 0..<79 {
            let file = root.appendingPathComponent("provider-\(i)")
            try Data("item \(i)".utf8).write(to:file)
            let provider = NSItemProvider(source:file)
            try await transfer.copy(provider,UTType(),receipt)
            provider.finished.wait()
            precondition(!FileManager.default.fileExists(atPath:file.path))
        }
        let transient = root.appendingPathComponent("transient.txt")
        try Data("item 79".utf8).write(to:transient)
        let provider = NSItemProvider(source:transient)
        guard let copied = try await transfer.copyFileURL(provider,plan:receipt.nextCopy()) else {
            fatalError("file URL not received")
        }
        provider.finished.wait()
        precondition(!FileManager.default.fileExists(atPath:transient.path))
        try receipt.accept(copied)
        do { _ = try receipt.nextCopy(); fatalError("accepted item 81") } catch is Problem {}
        let safari = try await transfer.webPage(NSItemProvider(source:nil))
        receipt.input.link = safari?.link
        receipt.input.selection = safari?.selection
        receipt.input.html = safari?.html
        let hidden = try inbox.list()
        precondition(hidden.isEmpty)
        let id = try receipt.commit()
        let committed = try inbox.list()
        precondition(committed.count == 1 && committed[0].files.count == 80)
        precondition(committed[0].selection == "选区" && committed[0].html == "<p>原文</p>")
        precondition(committed[0].link == "https://example.org/post")
        for i in 0..<80 {
            let data = try Data(contentsOf:inbox.folder(id).appendingPathComponent("\(i).txt"))
            precondition(data == Data("item \(i)".utf8))
        }
        let task = Task { @MainActor in
            let cancelled = try inbox.start()
            let file = root.appendingPathComponent("cancel")
            try Data("cancel".utf8).write(to:file)
            let provider = NSItemProvider(source:file)
            defer { provider.finished.wait() }
            try await transfer.copy(provider,UTType(),cancelled)
            try cancelled.commit()
        }
        task.cancel()
        do { try await task.value; fatalError("cancelled receipt committed") } catch is CancellationError {}
        let final = try inbox.list()
        precondition(final.count == 1)
        print("PASS · Swift 6 Sendable callback · expired URL fallback · 80 ordered files incl ephemeral URL · limit enforced · Safari fields · missing input · cancellation")
    }
}
SWIFT
swiftc "${flags[@]}" -I "$scratch" -L "$scratch" -lIntake "$scratch/Transfer.swift" -o "$scratch/check"
LD_LIBRARY_PATH="$scratch"${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH} "$scratch/check"
