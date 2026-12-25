import UIKit
import UniformTypeIdentifiers
import Intake

private struct SharedPage: Sendable {
    let link: String?
    let html: String?
    let selection: String?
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
                                  let copied = try await copyFileURL(provider, plan: receipt.nextCopy()) {
                            try receipt.accept(copied)
                        } else if let type = provider.registeredTypeIdentifiers.compactMap({ UTType($0) }).first(where: {
                            $0.conforms(to:.image) || $0.conforms(to:.movie) || $0.conforms(to:.pdf) || $0.conforms(to:.html)
                        }) {
                            try await copy(provider,type,receipt)
                        } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                                  let url = try await value(provider, .url, decode: { $0 as? URL }), url.web {
                            if receipt.input.link == nil { receipt.input.link = url.absoluteString }
                            else if url.absoluteString != receipt.input.link { extra.append(url.absoluteString) }
                        } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                                  let text = try await value(provider, .plainText, decode: { $0 as? String }) {
                            receipt.input.text += text + "\n"
                        } else if let type = provider.registeredTypeIdentifiers.compactMap({ UTType($0) }).first {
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
                label.text = "已接收，打开摘存预览"
                close.isHidden = true
                try await Task.sleep(for:.milliseconds(450))
                context.completeRequest(returningItems:nil)
            } catch is CancellationError {
                if !Task.isCancelled { label.text = "分享方已取消，请重新分享。" }
            } catch { label.text = "接收未完成\n" + error.localizedDescription }
        }
    }

    // The callback can run on any queue. Project each NSSecureCoding result
    // there and carry only a Sendable value back to the UI and mutable receipt.
    private func value<T: Sendable>(_ provider: NSItemProvider, _ type: UTType,
                                    decode: @escaping @Sendable (Any) throws -> T?) async throws -> T? {
        let result: T? = try await withCheckedThrowingContinuation { continuation in
            provider.loadItem(forTypeIdentifier: type.identifier, options: nil) { item, error in
                do {
                    if let error { throw error }
                    continuation.resume(returning: try item.flatMap(decode))
                } catch { continuation.resume(throwing: error) }
            }
        }
        try Task.checkCancellation()
        return result
    }

    private func webPage(_ provider: NSItemProvider) async throws -> SharedPage? {
        let key = NSExtensionJavaScriptPreprocessingResultsKey
        return try await value(provider, .propertyList) { item in
            guard let result = item as? [String: Any], let page = result[key] as? [String: Any] else { return nil }
            return SharedPage(link: page["url"] as? String, html: page["html"] as? String,
                              selection: page["selection"] as? String)
        }
    }

    private func copyFileURL(_ provider: NSItemProvider, plan: Receipt.CopyPlan) async throws -> Receipt.Attachment? {
        try await value(provider, .fileURL) { item in
            guard let url = item as? URL, url.isFileURL else { return nil }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            return try plan.copy(url)
        }
    }

    private func copy(_ provider:NSItemProvider, _ type:UTType, _ receipt:Receipt) async throws {
        let plan = try receipt.nextCopy()
        let fallback = type.preferredFilenameExtension
        let file: Receipt.Attachment = try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier:type.identifier) { url,error in
                // The file can be deleted as soon as this completion returns.
                do {
                    guard let url else { throw error ?? Problem("附件失效，请重新分享。") }
                    continuation.resume(returning:try plan.copy(url,fallback:fallback))
                } catch { continuation.resume(throwing:error) }
            }
        }
        try Task.checkCancellation()
        try receipt.accept(file)
    }
    @objc private func cancel() {
        watchdog?.cancel()
        receiving?.cancel()
        extensionContext?.cancelRequest(withError: CancellationError())
    }
}
