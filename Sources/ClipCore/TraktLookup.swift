import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Intake

/// Explicit, transient catalog lookup. A Trakt response must never enter a
/// Clip, a page capture, the search index, an export or an upload queue.
public struct TraktLookup: Sendable {
    public struct Summary: Sendable {
        public let title, overview: String
        public let year: Int?
    }

    private static var configuredID: String? {
        (Bundle.main.object(forInfoDictionaryKey: "ClipFlowTraktClientID") as? String)
            .flatMap(validID)
    }
    public static var configured: Bool { configuredID != nil }

    private static func validID(_ value: String) -> String? {
        value.wholeMatch(of: #/[a-zA-Z0-9_-]{16,128}/#) == nil ? nil : value
    }

    private let clientID, resource: String
    public let work: String
    public init?(source: URL) {
        guard let clientID = Self.configuredID else { return nil }
        self.init(source:source,clientID:clientID)
    }

    init?(source: URL, clientID: String) {
        guard PublicWeb.allowed(source), source.port == nil, source.user == nil, source.password == nil,
              ["trakt.tv","www.trakt.tv","app.trakt.tv"].contains(source.host),
              source.query == nil, source.fragment == nil,
              let match = source.path.wholeMatch(of:#//(movies|shows)/([a-z0-9][a-z0-9_-]{0,199})/?/#),
              let resource = PageAdapter.forURL(source).contentID(source),
              resource == "\(match.1)/\(match.2)", let key = Self.validID(clientID) else { return nil }
        self.clientID = key
        self.resource = resource
        work = String(match.2)
    }

    var request: URLRequest {
        // The endpoint is fixed. Never forward the source URL, cookies,
        // OAuth credentials or user-provided query parameters.
        let endpoint = URL(string:"https://api.trakt.tv/\(resource)?extended=full")!
        var request = URLRequest(url:endpoint,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:20)
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue("2",forHTTPHeaderField:"trakt-api-version")
        request.setValue(clientID,forHTTPHeaderField:"trakt-api-key")
        request.setValue("ClipFlow/0.1.0",forHTTPHeaderField:"User-Agent")
        return request
    }

    func summary(_ data: Data) throws -> Summary {
        struct Record: Decodable {
            struct IDs: Decodable { let trakt:Int; let slug:String? }
            let ids: IDs
            let title, overview: String
            let year: Int?
        }
        guard data.count <= 256 << 10, let item = try? JSONDecoder().decode(Record.self,from:data),
              item.ids.trakt > 0, work.utf8.allSatisfy({ (48...57).contains($0) }) ?
                  String(item.ids.trakt) == work : item.ids.slug == work,
              let title = item.title.blankNil, title.count <= 400,
              let text = item.overview.blankNil, text.count <= 32_000 else {
            throw Problem("Trakt 未返回匹配的作品简介，请核对原链接。")
        }
        return Summary(title:title,overview:text,year:item.year)
    }
}
