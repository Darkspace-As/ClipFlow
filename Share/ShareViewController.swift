import UIKit
import UniformTypeIdentifiers
import Intake

private struct SharedPage: Sendable {
    let link: String?
    let html: String?
    let selection: String?
}

// NSItemProvider callbacks may outlive cancellation or never arrive. The lock
// protects just the claim and the continuation, never the file copy or resume.
private final class ProviderRequest<Value:Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting:CheckedContinuation<Value,Error>?
    private var progress:Progress?
    private var cancelled = false
    private var claimed = false

    func install(_ continuation:CheckedContinuation<Value,Error>) -> Bool {
        lock.lock()
        if cancelled {
            lock.unlock()
            continuation.resume(throwing:CancellationError())
            return false
        }
        waiting = continuation
        lock.unlock()
        return true
    }

    func watch(_ token:Progress) {
        lock.lock()
        let stop = cancelled
        if waiting != nil { progress = token }
        lock.unlock()
        if stop { token.cancel() }
    }

    func complete(_ work:() throws -> Value) {
        lock.lock()
        guard !claimed, waiting != nil else { lock.unlock(); return }
        claimed = true
        lock.unlock()
        let result = Result { try work() }
        lock.lock()
        let continuation = waiting
        waiting = nil
        progress = nil
        lock.unlock()
        continuation?.resume(with:result)
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let continuation = waiting, token = progress
        waiting = nil
        progress = nil
        lock.unlock()
        continuation?.resume(throwing:CancellationError())
        token?.cancel()
    }
}

@MainActor final class ShareViewController: UIViewController {
    private var receiving: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private let label = UILabel()
    private let close = UIButton(type:.system)
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        label.text = "正在接收…"
        label.numberOfLines = 0
        label.font = .preferredFont(forTextStyle:.headline)
        label.adjustsFontForContentSizeCategory = true
        close.setTitle("关闭",for:.normal)
        close.addTarget(self,action:#selector(cancel),for:.touchUpInside)
        let stack = UIStackView(arrangedSubviews:[label,close])
        stack.axis = .vertical
        stack.spacing = 20
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo:view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo:view.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo:view.layoutMarginsGuide.widthAnchor)
        ])
        watchdog = Task { @MainActor [weak self] in
            do { try await Task.sleep(for:.seconds(45)) } catch { return }
            guard let self, receiving != nil else { return }
            receiving?.cancel()
            label.text = "分享方长时间未提供附件，请关闭后分批分享。"
        }
        receiving = Task { @MainActor in
            defer { watchdog?.cancel(); receiving = nil }
            do {
                guard let context = extensionContext else { throw Problem("未收到分享内容。") }
                let inbox = try Inbox.shared()
                let receipt = try inbox.start()
                if let build = Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String {
                    let sha = Bundle.main.object(forInfoDictionaryKey:"ClipFlowRevision") as? String ?? ""
                    receipt.input.extensionBuild = sha.isEmpty ? build : build + " · " + String(sha.prefix(12))
                }
                var extra: [String] = []
                for item in context.inputItems.compactMap({ $0 as? NSExtensionItem }) {
                    if let text = item.attributedContentText?.string { receipt.input.text += text + "\n" }
                    for provider in item.attachments ?? [] {
                        try Task.checkCancellation()
                        if provider.hasItemConformingToTypeIdentifier(UTType.propertyList.identifier),
                           let page = try await webPage(provider) {
                            if let prior = receipt.input.link, prior != page.link { extra.append(prior) }
                            receipt.input.link = page.link ?? receipt.input.link
                            receipt.input.html = page.html
                            receipt.input.selection = page.selection
                        } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
                                  let copied = try await copyFileURL(provider, plan:receipt.nextCopy(),fallback:extensionHint(provider)) {
                            try receipt.accept(copied)
                        } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                                  let url = try await webLink(provider) {
                            // A link provider may advertise a preview bitmap as a
                            // second representation. Keep the work URL in that case.
                            if receipt.input.link == nil { receipt.input.link = url.absoluteString }
                            else if url.absoluteString != receipt.input.link { extra.append(url.absoluteString) }
                        } else if let type = provider.registeredTypeIdentifiers.compactMap({ UTType($0) }).first(where: {
                            $0.conforms(to:.image) || $0.conforms(to:.movie) || $0.conforms(to:.pdf) || $0.conforms(to:.html) || $0.conforms(to:.zip)
                        }) {
                            try await copy(provider,type,receipt)
                        } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                                  let text = try await value(provider, .plainText, decode: Self.sharedString) {
                            receipt.input.text += text + "\n"
                        } else if let type = provider.registeredTypeIdentifiers.compactMap({ UTType($0) })
                            .first(where:{ !$0.conforms(to:.url) && $0 != .propertyList }) {
                            try await copy(provider,type,receipt)
                        } else { throw Problem("无法接收此附件，请从文件 App 导入。") }
                    }
                }
                // Safari selections may contain quoted URLs, not additional requests.
                let urls = receipt.input.html == nil && receipt.input.selection == nil ? Inbox.links(receipt.input.text) : []
                receipt.input.link = receipt.input.link ?? urls.first
                try Task.checkCancellation()
                try receipt.commit(additionalLinks:urls + extra)
                watchdog?.cancel()
                label.text = receipt.input.isSharedArchive ? "ZIP 已暂存，打开摘存确认恢复" : "已接收，打开摘存预览"
                close.isHidden = true
                try await Task.sleep(for:.milliseconds(450))
                context.completeRequest(returningItems:nil)
            } catch is CancellationError {
                if !Task.isCancelled { label.text = "分享方已取消，请重新分享。" }
            } catch { label.text = "接收未完成\n" + error.localizedDescription }
        }
    }

    private func extensionHint(_ provider:NSItemProvider) -> String? {
        provider.registeredTypeIdentifiers.compactMap { UTType($0)?.preferredFilenameExtension }
            .first(where:{ Receipt.allowed.contains($0) || $0 == "zip" })
    }

    // The callback can run on any queue. Project each NSSecureCoding result
    // there and carry only a Sendable value back to the UI and mutable receipt.
    private func value<T: Sendable>(_ provider: NSItemProvider, _ type: UTType,
                                    decode: @escaping @Sendable (Any) throws -> T?) async throws -> T? {
        let request = ProviderRequest<T?>()
        let result: T? = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard request.install(continuation) else { return }
                provider.loadItem(forTypeIdentifier:type.identifier,options:nil) { item,error in
                    request.complete {
                        if let error { throw error }
                        return try item.flatMap(decode)
                    }
                }
            }
        } onCancel: { request.cancel() }
        try Task.checkCancellation()
        return result
    }

    private nonisolated static let sharedString:@Sendable (Any) -> String? = { item in
        if let text = item as? String { return text }
        guard let bytes = item as? Data, bytes.count <= 2 << 20 else { return nil }
        return String(data:bytes,encoding:.utf8)
    }
    private nonisolated static let sharedURL:@Sendable (Any) -> URL? = { item in
        if let url = item as? URL { return url }
        guard let text = sharedString(item), text.utf8.count <= 8192 else { return nil }
        return URL(string:text.trimmingCharacters(in:.whitespacesAndNewlines))
    }

    private func webLink(_ provider:NSItemProvider) async throws -> URL? {
        do {
            guard let url = try await value(provider,.url,decode:Self.sharedURL), url.web else { return nil }
            return url
        } catch {
            try Task.checkCancellation()
            // An optional URL representation can fail while the real file or
            // text is available. Never persist an opaque URL as a local file.
            if provider.registeredTypeIdentifiers.contains(where:{ $0 != UTType.url.identifier }) { return nil }
            throw error
        }
    }

    private func webPage(_ provider: NSItemProvider) async throws -> SharedPage? {
        let key = NSExtensionJavaScriptPreprocessingResultsKey
        return try await value(provider, .propertyList) { item in
            guard let result = item as? [String: Any], let page = result[key] as? [String: Any] else { return nil }
            guard let raw = page["url"] as? String, let url = URL(string:raw), url.web else { return nil }
            return SharedPage(link:url.absoluteString, html:page["html"] as? String,
                              selection:page["selection"] as? String)
        }
    }

    private func copyFileURL(_ provider: NSItemProvider, plan: Receipt.CopyPlan, fallback:String? = nil) async throws -> Receipt.Attachment? {
        try await value(provider, .fileURL) { item in
            guard let url = Self.sharedURL(item), url.isFileURL else { return nil }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            return try plan.copy(url,fallback:fallback)
        }
    }

    private func copy(_ provider:NSItemProvider, _ type:UTType, _ receipt:Receipt) async throws {
        let plan = try receipt.nextCopy()
        let fallback = type.preferredFilenameExtension
        let request = ProviderRequest<Receipt.Attachment>()
        let file: Receipt.Attachment = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard request.install(continuation) else { return }
                let progress = provider.loadFileRepresentation(forTypeIdentifier:type.identifier) { url,error in
                    request.complete {
                        guard let url else { throw error ?? Problem("附件失效，请重新分享。") }
                        return try plan.copy(url,fallback:fallback)
                    }
                }
                request.watch(progress)
            }
        } onCancel: { request.cancel() }
        try Task.checkCancellation()
        try receipt.accept(file)
    }
    @objc private func cancel() {
        watchdog?.cancel()
        receiving?.cancel()
        extensionContext?.cancelRequest(withError: CancellationError())
    }
}
