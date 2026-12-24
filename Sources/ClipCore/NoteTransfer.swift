import Foundation
import Intake
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Only the previewed text leaves the library. No implicit attachment uploads.
public struct NoteTransfer {
    public let item:UUID
    public var text:String
    public init(_ clip:Clip, source:Bool, personal:Bool) {
        item = clip.item
        var parts = [clip.displayTitle,ReadingDocument(clip.displayBody).plain(links:false)]
        if source, let link = clip.original { parts.append(link) }
        if personal { parts += [clip.personal.notes,clip.personal.highlights] }
        text = parts.filter { !$0.isEmpty }.joined(separator:"\n\n")
    }
    public func flomo() throws -> URL {
        var components = URLComponents()
        components.scheme = "flomo"
        components.host = "create"
        let safe = CharacterSet(charactersIn:"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard !text.isEmpty, text.utf16.count <= 5000, let value = text.addingPercentEncoding(withAllowedCharacters:safe)
        else { throw Problem("flomo 需要 1 至 5000 字，请缩短预览后重试。") }
        components.percentEncodedQuery = "content=" + value
        guard let url = components.url else { throw Problem("无法生成 flomo 草稿。") }
        return url
    }
    public func notion(parent:String,token:String) throws -> URLRequest {
        guard let id = UUID(uuidString:parent), !token.isEmpty,
              token.unicodeScalars.allSatisfy({ (33...126).contains($0.value) }) else {
            throw Problem("请配置 Notion 父页面 UUID 和有效的连接令牌。")
        }
        guard let first = text.blankNil else { throw Problem("请填写发送内容。") }
        let body:[String:Any] = ["parent":["page_id":id.uuidString],"markdown_version":"v2","markdown":"# " + first]
        let payload = try JSONSerialization.data(withJSONObject:body,options:.sortedKeys)
        guard payload.count < 480_000 else { throw Problem("文本过长，请分段发送或使用文件导出。") }
        var request = URLRequest(url:URL(string:"https://api.notion.com/v1/pages")!,timeoutInterval:40)
        request.httpMethod = "POST"
        request.httpBody = payload
        request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization")
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue("2026-12-01",forHTTPHeaderField:"Notion-Version")
        return request
    }
    public func deliveryKey(parent:String) -> String {
        let value = [item.uuidString,parent.lowercased(),text].joined(separator:"\n")
        return "notion.delivery." + SHA256.hash(data:Data(value.utf8)).map { String(format:"%02x",$0) }.joined()
    }
    public static func pageID(_ data:Data,status:Int) throws -> UUID {
        switch status {
        case 401,403,404: throw Problem("请检查令牌、父页面共享范围和新增内容权限。")
        case 429: throw Problem("服务请求过于频繁，请稍后重试。")
        case 400..<500: throw Problem("服务未接受此请求，请检查内容和父页面。")
        default: break
        }
        guard (200...299).contains(status), let result = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              result["object"] as? String == "page", let raw = result["id"] as? String,
              let id = UUID(uuidString:raw) else { throw Problem("未确认是否已创建页面，请先检查 Notion。") }
        return id
    }
}
