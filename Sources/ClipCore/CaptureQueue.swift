import Foundation
import Intake

public struct CaptureQueue {
    public let inputs: [Input]
    public let previews: [UUID:Clip]
    public let failures: [UUID:String]
    public let unreadable: [UUID]
    public let pendingDelivery: Bool
}

extension Library {
    private func interruption(_ id:UUID) -> URL { inbox.folder(id).at("interrupted.json") }

    public func captureQueue(excluding known:Set<UUID> = [], summariesOnly:Bool = false) throws -> CaptureQueue {
        let scan = try inbox.scan(excluding:known,summariesOnly:summariesOnly)
        var previews = [UUID:Clip](), failures = [UUID:String]()
        for input in scan.inputs {
            let id = input.id
            do {
                if let clip = try preview(id) { previews[id] = clip }
                else if fm.fileExists(atPath:interruption(id).path) {
                    failures[id] = try interruption(id).read(String.self)
                }
            } catch {
                failures[id] = "暂存预览无法读取，请重试。原始输入仍保留。"
            }
        }
        return CaptureQueue(inputs:scan.inputs,previews:previews,failures:failures,
                            unreadable:scan.unreadable,pendingDelivery:scan.pendingDelivery)
    }

    public func processCommitted(_ id:UUID, options:Options, explicit:Bool = false,
                                 recognize:(@Sendable (URL) throws -> String)? = nil) async throws -> Clip {
        let input:Input
        do { input = try inbox.load(id) }
        catch { throw Problem("原始分享暂时无法读取，请解锁后重试或重新分享。") }
        return try await processReceipt(input,options:options,explicit:explicit,recognize:recognize)
    }

    /// Write before starting work. A process death or hard error must not
    /// endlessly retry a problematic file on every launch. A published draft
    /// takes precedence even if the process died immediately after its rename.
    public func processReceipt(_ input:Input, options:Options, explicit:Bool = false,
                               recognize:(@Sendable (URL) throws -> String)? = nil) async throws -> Clip {
        let marker = interruption(input.id)
        try "上次提取中断，点按重试以继续。".persist(to:marker)
        do {
            let clip = try await prepare(input,options:options,explicit:explicit,recognize:recognize)
            try? fm.removeItem(at:marker)
            return clip
        } catch {
            if Task.isCancelled || error is CancellationError {
                try? fm.removeItem(at:marker)
            } else {
                let message = (error as? Problem)?.message ?? "提取未完成，请检查存储空间和原始文件后重试。"
                try? message.persist(to:marker)
            }
            throw error
        }
    }
}

public extension Clip {
    /// Scope this to the captured body and media, independent of cloud status.
    var localContentLabel: String {
        let files = assets.contains { $0.result == .saved && $0.path != nil }
        let text = !displayBody.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        if !text && !files {
            if bodyResult == .failed { return "正文未取得" }
            if original != nil { return "仅链接" }
            return "待补充"
        }
        if !text { return failedPictures.isEmpty && (unloadedImages ?? 0) == 0 && pictures.allSatisfy({ $0.result == .saved }) ? "本地附件" : "部分附件" }
        if bodyResult == .partial || bodyResult == .failed || (unloadedImages ?? 0) > 0 ||
            pictures.contains(where:{ $0.result != .saved }) { return "部分取得" }
        return "正文可离线阅读"
    }
}
