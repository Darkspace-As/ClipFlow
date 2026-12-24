import Foundation
import Intake
import ZIPFoundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

public enum FileDelivery: Equatable, Sendable {
    case markdown(item: UUID, snapshot: UUID)
    case libraryBackup

    fileprivate var receiptName: String {
        switch self {
        case .markdown(let item,_): return item.uuidString + ".json"
        case .libraryBackup: return "LibraryBackup.json"
        }
    }
}

/// A record of a completed write or content match. It contains no security-scoped
/// URL, bookmark or absolute device path. It cannot silently authorize later writes.
public struct DeliveryReceipt: Codable, Sendable {
    public let item: UUID?
    public let snapshot: UUID?
    public let folder: String
    public let path: String
    public let fingerprint: String
    public let checked: Date
    public let reused: Bool
    public let ubiquitous: Bool
}

public enum DeliveryProblem: LocalizedError {
    case conflict(String)
    case access
    case changed
    case invalid
    public var errorDescription: String? {
        switch self {
        case .conflict(let path): return "目标 \(path) 存在不同内容或无法核验。请保留原文件，另存一份或更换位置。"
        case .access: return "无法访问所选文件夹。请在“文件”中检查权限和下载状态，再重新选择。"
        case .changed: return "收藏已变更或已移入回收站，请返回重新选择。"
        case .invalid: return "无法确认目标内容完整。请检查可用空间或更换文件夹后重试。"
        }
    }
}

private enum SelectedFolder {
    static func write<T>(_ url: URL, perform: (URL) throws -> T) throws -> T {
        guard url.isFileURL else { throw DeliveryProblem.access }
        #if canImport(Darwin)
        let access = url.startAccessingSecurityScopedResource()
        #if os(iOS)
        guard access else { throw DeliveryProblem.access }
        #endif
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        var error: NSError?
        var result: Result<T, Error>?
        NSFileCoordinator().coordinate(writingItemAt:url,options:[],error:&error) { coordinated in
            result = Result { try perform(coordinated) }
        }
        if let error { throw error }
        guard let result else { throw DeliveryProblem.access }
        return try result.get()
        #else
        return try perform(url)
        #endif
    }

    static func directory(_ url: URL, create: Bool = false) throws -> URL {
        if create && !fm.fileExists(atPath:url.path) {
            try fm.createDirectory(at:url,withIntermediateDirectories:false)
        }
        // Do not follow a symlink in the selected folder's managed subtree.
        guard try fm.attributesOfItem(atPath:url.path)[.type] as? FileAttributeType == .typeDirectory
        else { throw DeliveryProblem.access }
        return url
    }

    static func copy(_ file: URL, to output: URL) throws {
        let input = try FileHandle(forReadingFrom:file)
        defer { try? input.close() }
        guard !fm.fileExists(atPath:output.path), fm.createFile(atPath:output.path,contents:nil) else {
            throw DeliveryProblem.access
        }
        let writer = try FileHandle(forWritingTo:output)
        do {
            while let chunk = try input.read(upToCount:1 << 20), !chunk.isEmpty {
                try Task.checkCancellation()
                try writer.write(contentsOf:chunk)
            }
            try writer.close()
        } catch {
            try? writer.close()
            throw error
        }
    }
}

extension Library {
    public func lastDelivery(_ source: FileDelivery) throws -> DeliveryReceipt? {
        let file = inbox.root.at("FileReceipts").at(source.receiptName)
        return fm.fileExists(atPath:file.path) ? try file.read(DeliveryReceipt.self) : nil
    }

    // Backups have a new creation time and ZIP entry timestamps on every attempt.
    // Derive identity ONLY from the verified inventory, independent of those dates.
    private func backupFingerprint(_ zip: URL, verified: Bool = false) throws -> String {
        struct Index: Decodable { let files: [Record] }
        if !verified { try verifyBackup(zip) }
        let archive = try Archive(url:zip,accessMode:.read)
        guard let entry = archive["ClipFlowBackup.json"] else { throw DeliveryProblem.invalid }
        var data = Data()
        let crc = try archive.extract(entry) { chunk in
            guard data.count + chunk.count <= 24 << 20 else { throw DeliveryProblem.invalid }
            data.append(chunk)
        }
        guard crc == entry.checksum else { throw DeliveryProblem.invalid }
        let files = try JSONDecoder().decode(Index.self,from:data).files.sorted { $0.path < $1.path }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys,.withoutEscapingSlashes]
        return SHA256.hash(data:try encoder.encode(files)).map { String(format:"%02x",$0) }.joined()
    }

    /// The caller supplies only the folder returned by the system picker. Build
    /// locally first, so provider coordination covers copying and verification only.
    public func deliver(_ source: FileDelivery, to selected: URL, saveAlongside: Bool = false) throws -> DeliveryReceipt {
        try Task.checkCancellation()
        let local: URL, digest: String, parent: String, name: String, suffix: String
        let item: UUID?, snapshot: UUID?
        switch source {
        case let .markdown(owner,id):
            guard let clip = try entries().first(where:{ $0.item == owner && $0.id == id && !$0.isTrashed }) else {
                throw DeliveryProblem.changed
            }
            item = owner
            snapshot = id
            local = try export(clip,zipped:false)
            parent = owner.uuidString
            name = id.uuidString
            suffix = ""
        case .libraryBackup:
            item = nil
            snapshot = nil
            local = try makeBackup()
            parent = "Backups"
            name = "ClipFlow"
            suffix = ".zip"
        }
        defer { try? fm.removeItem(at:local.deletingLastPathComponent()) }
        func fingerprint(_ url: URL) throws -> String {
            switch source {
            case .markdown:
                _ = try BundleIO.check(url)
                return try Record("manifest.json",in:url).sha256
            case .libraryBackup: return try backupFingerprint(url)
            }
        }
        // export() and makeBackup() have already validated their local output.
        switch source {
        case .markdown: digest = try Record("manifest.json",in:local).sha256
        case .libraryBackup: digest = try backupFingerprint(local,verified:true)
        }
        let receipt = try SelectedFolder.write(selected) { base -> DeliveryReceipt in
            try Task.checkCancellation()
            _ = try SelectedFolder.directory(base)
            let container = try SelectedFolder.directory(base.at("ClipFlow"),create:true)
            let destination = try SelectedFolder.directory(container.at(parent),create:true)
            #if canImport(Darwin)
            let ubiquitous = (try? base.resourceValues(forKeys:[.isUbiquitousItemKey]))?.isUbiquitousItem == true
            #else
            let ubiquitous = false
            #endif
            for index in 1...100 {
                try Task.checkCancellation()
                let variant = index == 1 ? "" : "-\(index)"
                let filename = "\(name)-\(digest.prefix(24))\(variant)\(suffix)"
                let target = destination.at(filename)
                let path = "ClipFlow/\(parent)/\(filename)" + (snapshot == nil ? "" : "/article.md")
                let exists = fm.fileExists(atPath:target.path)
                if exists {
                    if (try? fingerprint(target)) != digest {
                        try Task.checkCancellation()
                        guard saveAlongside else { throw DeliveryProblem.conflict(path) }
                        continue
                    }
                } else {
                    let stage = destination.at(".ClipFlow-" + UUID().uuidString)
                    try fm.createDirectory(at:stage,withIntermediateDirectories:false)
                    defer { try? fm.removeItem(at:stage) }
                    let pending = stage.at(filename)
                    switch source {
                    case .markdown:
                        try pending.at("assets").mkdir()
                        for path in try BundleIO.inventory(local) {
                            try SelectedFolder.copy(local.at(path),to:pending.at(path))
                        }
                    case .libraryBackup:
                        try SelectedFolder.copy(local,to:pending)
                    }
                    guard try fingerprint(pending) == digest else { throw DeliveryProblem.invalid }
                    try Task.checkCancellation()
                    // A racing writer cannot be overwritten. A retry compares the
                    // full fingerprint and can adopt a completed matching copy.
                    try fm.moveItem(at:pending,to:target)
                    guard try fingerprint(target) == digest else { throw DeliveryProblem.invalid }
                }
                return DeliveryReceipt(item:item,snapshot:snapshot,folder:selected.lastPathComponent,path:path,
                                       fingerprint:digest,checked:Date(),reused:exists,ubiquitous:ubiquitous)
            }
            throw Problem("目标中已有过多冲突副本，请选择其他文件夹。")
        }
        do {
            let folder = inbox.root.at("FileReceipts")
            try folder.mkdir()
            try receipt.persist(to:folder.at(source.receiptName))
        } catch {
            throw Problem("文件已写入并校验，但未保存本机记录。释放一些空间后重试，可复用已有副本。")
        }
        return receipt
    }
}
