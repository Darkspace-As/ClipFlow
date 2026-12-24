import UIKit
import UniformTypeIdentifiers
import Intake

final class ShareViewController: UIViewController {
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
        Task {
            do {
                guard let context = extensionContext else { throw Problem("未收到分享内容。") }
                let inbox = try Inbox.shared()
                let receipt = try inbox.start()
                var extra: [String] = []
                for item in context.inputItems.compactMap({ $0 as? NSExtensionItem }) {
                    if let text = item.attributedContentText?.string { receipt.input.text += text + "\n" }
                    for provider in item.attachments ?? [] {
                        if provider.hasItemConformingToTypeIdentifier(UTType.propertyList.identifier),
                           let result = try await provider.loadItem(forTypeIdentifier:UTType.propertyList.identifier) as? [String:Any],
                           let page = result[NSExtensionJavaScriptPreprocessingResultsKey] as? [String:Any] {
                            receipt.input.link = page["url"] as? String
                            receipt.input.html = page["html"] as? String
                            receipt.input.selection = page["selection"] as? String
                        } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
                                  let url = try await provider.loadItem(forTypeIdentifier:UTType.fileURL.identifier) as? URL {
                            try receipt.copy(url)
                        } else if let type = provider.registeredTypeIdentifiers.compactMap({ UTType($0) }).first(where: {
                            $0.conforms(to:.image) || $0.conforms(to:.movie) || $0.conforms(to:.pdf) || $0.conforms(to:.html)
                        }) {
                            try await copy(provider,type,receipt)
                        } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                                  let url = try await provider.loadItem(forTypeIdentifier:UTType.url.identifier) as? URL, url.web {
                            if receipt.input.link == nil { receipt.input.link = url.absoluteString }
                            else if url.absoluteString != receipt.input.link { extra.append(url.absoluteString) }
                        } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                                  let text = try await provider.loadItem(forTypeIdentifier:UTType.plainText.identifier) as? String {
                            receipt.input.text += text + "\n"
                        } else if let type = provider.registeredTypeIdentifiers.compactMap({ UTType($0) }).first {
                            try await copy(provider,type,receipt)
                        } else { throw Problem("无法接收此附件，请从文件 App 导入。") }
                    }
                }
                let urls = Inbox.links(receipt.input.text)
                receipt.input.link = receipt.input.link ?? urls.first
                try receipt.commit()
                for link in Set(urls + extra) where link != receipt.input.link { try inbox.enqueue(link) }
                label.text = "已接收，打开摘存预览"
                close.isHidden = true
                try? await Task.sleep(for:.milliseconds(450))
                context.completeRequest(returningItems:nil)
            } catch { label.text = "接收未完成\n" + error.localizedDescription }
        }
    }

    private func copy(_ provider:NSItemProvider, _ type:UTType, _ receipt:Receipt) async throws {
        let plan = try receipt.nextCopy()
        let fallback = type.preferredFilenameExtension
        let file: Receipt.Attachment = try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier:type.identifier) { url,error in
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
    @objc private func cancel() { extensionContext?.cancelRequest(withError:CancellationError()) }
}
