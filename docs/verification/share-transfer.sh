#!/usr/bin/env bash
# Linux Swift 6, no Apple SDK. Exercise the production method with a Sendable fake provider.
set -euo pipefail
scratch=$(mktemp -d)
trap 'rm -f "$scratch"/Intake.* "$scratch/libIntake.so" "$scratch/Transfer.swift" "$scratch/check"; rmdir "$scratch"' EXIT
flags=(-swift-version 6 -strict-concurrency=complete -warnings-as-errors -parse-as-library)
swiftc "${flags[@]}" -module-name Intake -emit-module -emit-module-path "$scratch/Intake.swiftmodule" \
    -emit-library -o "$scratch/libIntake.so" Sources/Intake/*.swift
cat > "$scratch/Transfer.swift" <<'SWIFT'
import Foundation
import Intake

struct UTType {
    let identifier = "public.plain-text"
    let preferredFilenameExtension: String? = "txt"
}
struct NSItemProvider {
    let source: URL?
    let finished = DispatchGroup()
    func loadFileRepresentation(forTypeIdentifier: String,
            completionHandler: @escaping @Sendable (URL?, Error?) -> Void) {
        DispatchQueue.global().async(group:finished) { [source] in
            completionHandler(source,source == nil ? Problem("失效") : nil)
            if let source { try! FileManager.default.removeItem(at:source) }
        }
    }
}

@main @MainActor struct Transfer {
SWIFT
# Keep the exact callback body under test, including its capture list and isolation.
sed -n '/^    private func copy(_ provider:/,/^    }$/p' Share/ShareViewController.swift >> "$scratch/Transfer.swift"
cat >> "$scratch/Transfer.swift" <<'SWIFT'
    static func main() async throws {
        let transfer = Transfer()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let inbox = Inbox(root:root)
        let receipt = try inbox.start()
        do {
            try await transfer.copy(NSItemProvider(source:nil),UTType(),receipt)
            fatalError("a missing file was accepted")
        } catch let error as Problem { precondition(error.message == "失效") }
        for i in 0..<80 {
            let file = root.appendingPathComponent("provider-\(i)")
            try Data("item \(i)".utf8).write(to:file)
            let provider = NSItemProvider(source:file)
            try await transfer.copy(provider,UTType(),receipt)
            provider.finished.wait()
            precondition(!FileManager.default.fileExists(atPath:file.path))
        }
        let hidden = try inbox.list()
        precondition(hidden.isEmpty)
        let id = try receipt.commit()
        let committed = try inbox.list()
        precondition(committed.count == 1 && committed[0].files.count == 80)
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
        print("PASS · Swift 6 Sendable callback · 80 ordered files · missing input · cancellation")
    }
}
SWIFT
swiftc "${flags[@]}" -I "$scratch" -L "$scratch" -lIntake "$scratch/Transfer.swift" -o "$scratch/check"
LD_LIBRARY_PATH="$scratch"${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH} "$scratch/check"
