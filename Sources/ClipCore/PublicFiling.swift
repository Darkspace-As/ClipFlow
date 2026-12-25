import Foundation
import Intake
#if canImport(PDFKit)
import PDFKit
#endif

/// A filing URL is a document, not a post by the hosting site's users.
enum PublicFiling {
    static func accepts(_ url: URL) -> Bool {
        PublicWeb.allowed(url) && url.host == "stockn.xueqiu.com" && url.port == nil &&
        url.query == nil && url.fragment == nil && url.path.wholeMatch(of:#//[A-Z0-9]{2,20}/[0-9]{6,32}\.pdf/#) != nil
    }

    static func capture(_ response: Fetch, requested: URL, to folder: URL, clip: inout Clip) throws {
        let bytes = response.data
        guard accepts(requested), response.finalURL == requested, response.type == "application/pdf",
              bytes.count <= 5 << 20, bytes.starts(with:"%PDF-".utf8),
              bytes.suffix(1024).range(of:Data("%%EOF".utf8)) != nil else {
            throw Problem("公开文档不完整或链接已变化，请核对原件后从文件导入。")
        }
        var pages = [String]()
        #if canImport(PDFKit)
        guard let pdf = PDFDocument(data:bytes), !pdf.isLocked, pdf.pageCount > 0 else {
            throw Problem("文档无法读取或需要解锁，请自行核实文件。")
        }
        if pdf.allowsCopying {
            var remaining = 256 << 10
            for index in 0..<min(32,pdf.pageCount) {
                try Task.checkCancellation()
                guard let text = pdf.page(at:index)?.string?.blankNil else { continue }
                guard remaining >= text.utf8.count else { break }
                remaining -= text.utf8.count
                pages.append("### 第 \(index+1) 页\n\n" + text.replacingOccurrences(of:"&",with:"&amp;")
                    .replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:"![",with:"!&#91;"))
            }
        }
        #endif
        let path = "assets/0.pdf"
        try bytes.write(to:folder.at(path),options:.atomic)
        clip.title = requested.pathComponents.dropFirst().joined(separator:" · ")
        clip.sourceKind = "文档"
        clip.provenance = "雪球公开 PDF 原件"
        clip.markdown = pages.joined(separator:"\n\n")
        clip.bodyResult = pages.isEmpty ? .skipped : .partial
        clip.warnings.append(pages.isEmpty ? "已保存 PDF 原件，未提取可搜索的文字。" : "仅索引前 32 页内可读取的部分文字，完整内容见 PDF 原件。")
        clip.assets = [Asset(role:.document,order:0,source:requested.absoluteString,path:path,size:bytes.count,type:"pdf",result:.saved)]
    }
}
