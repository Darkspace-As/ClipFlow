import Foundation
import CoreText
import UIKit
import ImageIO
import QuickLookThumbnailing
import ClipCore
import Intake

/// System-generated preview only. Markdown archives keep the original bytes.
enum VectorPreview {
    static func image(_ file:URL, limit:Int) async throws -> UIImage {
        let unavailable = Problem("系统无法预览此矢量图，可用 Markdown ZIP 保留原件。")
        guard BundleIO.isStaticVector(file) else { throw unavailable }
        let size = CGFloat(min(2400,max(limit,64)))
        let request = QLThumbnailGenerator.Request(fileAt:file,size:CGSize(width:size,height:size),
                                                   scale:1,representationTypes:.thumbnail)
        let result = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for:request)
        try Task.checkCancellation()
        guard let result, result.type == .thumbnail else { throw unavailable }
        return result.uiImage
    }
}

/// Printable article, distinct from an archive. Images must match saved
/// attachment paths. No renderer fetches anything, including remote images.
enum ReadingExport {
    enum Format { case folder, zip, pdf, image }

    private enum Piece {
        case text(CTFrame, CGFloat)
        case image(URL, CGRect)
    }

    private struct Page {
        var pieces: [Piece] = []
        var bottom: CGFloat = 0
    }

    private struct Layout {
        let width: CGFloat
        let limit: CGFloat
        let margin: CGFloat
        var page: Page
        var pages: [Page] = []
        var textWidth: CGFloat { width - 2 * margin }
        var space: CGFloat { limit - margin - page.bottom }

        init(image: Bool) {
            width = image ? 900 : 595
            limit = image ? 5000 : 842
            margin = image ? 50 : 42
            page = Page(bottom: margin)
        }

        mutating func advance() {
            if !page.pieces.isEmpty { pages.append(page) }
            page = Page(bottom: margin)
        }

        mutating func append(_ text: String, font: UIFont, spacing: CGFloat) throws {
            guard !text.isEmpty else { return }
            let style = NSMutableParagraphStyle()
            style.lineSpacing = spacing
            style.lineBreakMode = .byWordWrapping
            let attributed = NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: UIColor.black, .paragraphStyle: style
            ])
            let setter = CTFramesetterCreateWithAttributedString(attributed as CFAttributedString)
            var start = 0
            while start < attributed.length {
                try Task.checkCancellation()
                if space < font.lineHeight + 4 { advance() }
                let area = CGRect(x: 0, y: 0, width: textWidth, height: space)
                let range = CFRange(location: start, length: attributed.length - start)
                let frame = CTFramesetterCreateFrame(setter, range, CGPath(rect: area, transform: nil), nil)
                let visible = CTFrameGetVisibleStringRange(frame)
                guard visible.location == start && visible.length > 0 else {
                    if !page.pieces.isEmpty { advance(); continue }
                    throw Problem("当前段落无法完整排版，请改用 Markdown 导出。")
                }
                // A frame's origin uses the bottom of the available area. Keep
                // that height even if the last image page is cropped to fit.
                page.pieces.append(.text(frame, page.bottom + area.height))
                start += visible.length
                if start < attributed.length {
                    advance()
                } else {
                    let used = CTFramesetterSuggestFrameSizeWithConstraints(setter, visible, nil, area.size, nil)
                    page.bottom += ceil(used.height) + spacing + 7
                }
            }
        }

        mutating func append(_ file: URL) throws {
            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
                  let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = info[kCGImagePropertyPixelWidth] as? Int, width > 0,
                  let height = info[kCGImagePropertyPixelHeight] as? Int, height > 0 else {
                throw Problem("有本地图片无法读取，请检查附件或改用 ZIP 归档。")
            }
            let rotated = (info[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
            let aspect = rotated ? CGFloat(height) / CGFloat(width) : CGFloat(width) / CGFloat(height)
            let heightLimit = min(limit - 2 * margin, textWidth * 2.8)
            let h = min(heightLimit, textWidth / aspect)
            if space < h { advance() }
            let w = h * aspect
            let box = CGRect(x: (self.width - w) / 2, y: page.bottom, width: w, height: h)
            page.pieces.append(.image(file, box))
            page.bottom += h + 10
        }

        func draw(_ page: Page, in context: CGContext) throws {
            for piece in page.pieces {
                try Task.checkCancellation()
                switch piece {
                case .text(let frame, let bottom):
                    context.saveGState()
                    context.textMatrix = .identity
                    context.translateBy(x: margin, y: bottom)
                    context.scaleBy(x: 1, y: -1)
                    CTFrameDraw(frame, context)
                    context.restoreGState()
                case .image(let file, let rect):
                    try autoreleasepool {
                        let size = Int(ceil(max(rect.width, rect.height) * 2))
                        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
                              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                                kCGImageSourceCreateThumbnailFromImageAlways: true,
                                kCGImageSourceCreateThumbnailWithTransform: true,
                                kCGImageSourceThumbnailMaxPixelSize: size
                              ] as CFDictionary) else {
                            throw Problem("图片解码失败，已停止导出。可尝试导出 ZIP 原件。")
                        }
                        UIImage(cgImage: image).draw(in: rect)
                    }
                }
            }
        }
    }

    private static func pictureURL(_ asset: Asset, root: URL) throws -> URL {
        guard root.isFileURL, asset.result == .saved, let path = asset.path,
              path.wholeMatch(of: #/assets/[0-9]{1,4}\.[a-z0-9]{1,6}/#) != nil else {
            throw Problem("图片引用无效，已停止导出。")
        }
        let file = root.appending(path: path)
        let folder = root.resolvingSymlinksInPath().appending(path: "assets")
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard file.resolvingSymlinksInPath().deletingLastPathComponent().path == folder.path,
              info.isRegularFile == true, info.isSymbolicLink != true,
              let expected = asset.size, expected > 0, info.fileSize == expected else {
            throw Problem("图片缺失或大小与归档不符，请检查原件或从备份恢复。")
        }
        return file
    }

    static func make(_ clip: Clip, root: URL, format: Format) async throws -> URL {
        let temporary = FileManager.default.temporaryDirectory.appending(path:UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:temporary) }
        func printable(_ asset:Asset) async throws -> URL {
            let source = try pictureURL(asset,root:root)
            guard source.pathExtension == "svg" else { return source }
            let bitmap = try await VectorPreview.image(source,limit:2000)
            guard let data = bitmap.pngData() else { throw Problem("矢量图转换失败，请使用 Markdown ZIP。") }
            try FileManager.default.createDirectory(at:temporary,withIntermediateDirectories:true)
            let file = temporary.appending(path:asset.id.uuidString + ".png")
            try data.write(to:file,options:.atomic)
            return file
        }
        let pictures = clip.pictures.filter { $0.path != nil && $0.role != .comment && $0.role != .icon && $0.role != .avatar }
        let image = format == .image
        var layout = Layout(image: image)
        let title = UIFont.boldSystemFont(ofSize: image ? 46 : 26)
        let body = UIFont.systemFont(ofSize: image ? 29 : 15)
        let caption = UIFont.systemFont(ofSize: image ? 23 : 12)
        let intro = [clip.displayAuthor, clip.platform, clip.publishedText ?? clip.published?.formatted(), clip.original]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        try layout.append(clip.displayTitle, font: title, spacing: 10)
        try layout.append(intro, font: caption, spacing: 6)
        var printed = Set<String>()
        for block in ReadingDocument(clip.displayBody).blocks {
            try Task.checkCancellation()
            if let path = block.imagePath, let asset = pictures.first(where: { $0.path == path }) {
                let file = try await printable(asset)
                try layout.append(file)
                try layout.append(asset.caption ?? block.plain(links: false), font: caption, spacing: 6)
                printed.insert(path)
            } else {
                let font = block.heading == 0 ? body : UIFont.boldSystemFont(ofSize: body.pointSize + 3)
                try layout.append(block.plain(links: true), font: font, spacing: image ? 12 : 7)
            }
        }
        for asset in pictures.sorted(by: { $0.order < $1.order }) {
            if let path = asset.path, printed.insert(path).inserted {
                let file = try await printable(asset)
                try layout.append(file)
                if let captionText = asset.caption { try layout.append(captionText, font: caption, spacing: 6) }
            }
        }
        for (label, content) in [("摘录出处", clip.excerptSource), ("被选文字", clip.separateSelection), ("分享附文", clip.sharedText),
                                  ("用户补充", clip.correction), ("本机图片识别文字", clip.ocr)] {
            if let text = content, !text.isEmpty {
                try layout.append(label, font: caption, spacing: 5)
                try layout.append(text, font: body, spacing: 8)
            }
        }
        layout.advance()
        guard !layout.pages.isEmpty else { throw Problem("没有可导出的正文或图片。") }
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            if !image {
                let url = folder.appending(path: "ClipFlow.pdf")
                let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: layout.width, height: layout.limit))
                var failure: Error?
                try renderer.writePDF(to: url) { context in
                    do {
                        for page in layout.pages {
                            try Task.checkCancellation()
                            context.beginPage()
                            try layout.draw(page, in: context.cgContext)
                        }
                    } catch { failure = error }
                }
                if let failure { throw failure }
                guard let pdf = CGPDFDocument(url as CFURL), pdf.numberOfPages == layout.pages.count else {
                    throw Problem("PDF 页数不完整，已停止分享。请检查可用空间。")
                }
                return url
            }
            var parts: [URL] = []
            for (index, page) in layout.pages.enumerated() {
                try Task.checkCancellation()
                let url = folder.appending(path: String(format: "ClipFlow-%04d.png", index + 1))
                try autoreleasepool {
                    let settings = UIGraphicsImageRendererFormat()
                    settings.scale = 1
                    settings.opaque = true
                    let size = CGSize(width: layout.width, height: min(layout.limit, ceil(page.bottom + layout.margin)))
                    let renderer = UIGraphicsImageRenderer(size: size, format: settings)
                    var failure: Error?
                    let output = renderer.pngData { context in
                        UIColor.white.setFill()
                        context.fill(CGRect(origin: .zero, size: size))
                        do { try layout.draw(page, in: context.cgContext) }
                        catch { failure = error }
                    }
                    if let failure { throw failure }
                    guard let encoded = CGImageSourceCreateWithData(output as CFData, nil),
                          CGImageSourceGetStatus(encoded) == .statusComplete,
                          CGImageSourceGetCount(encoded) == 1 else {
                        throw Problem("长图生成不完整，请改用 PDF 或 ZIP。")
                    }
                    try output.write(to: url, options: .atomic)
                }
                parts.append(url)
            }
            if parts.count == 1 { return parts[0] }
            let zip = folder.appending(path: "ClipFlow-Images.zip")
            try ReadingImageSequence.zip(parts, to: zip)
            for file in parts { try files.removeItem(at: file) }
            return zip
        } catch {
            try? files.removeItem(at: folder)
            throw error
        }
    }
}
