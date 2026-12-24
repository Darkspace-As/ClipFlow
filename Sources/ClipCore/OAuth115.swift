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
#if canImport(Security)
import Security
#endif

struct Reply {
    let body: Data
    var headers: [String:String] = [:]
    var status: Int = 200
}
protocol Transport {
    func send(_ request:URLRequest) async throws -> Reply
}
final class HTTPS: NSObject, URLSessionTaskDelegate, Transport, @unchecked Sendable {
    func urlSession(_ session:URLSession, task:URLSessionTask, willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest, completionHandler:@escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    func send(_ request:URLRequest) async throws -> Reply {
        guard request.url?.scheme == "https" else { throw Problem("需要安全的传输地址。") }
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        let session = URLSession(configuration:config,delegate:self,delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let (body,response) = try await session.data(for:request)
        guard let http = response as? HTTPURLResponse else { throw Problem("连接失败，请检查网络。") }
        var headers: [String:String] = [:]
        for (key,value) in http.allHeaderFields { headers[String(describing:key).lowercased()] = String(describing:value) }
        return Reply(body:body,headers:headers,status:http.statusCode)
    }
}

struct Pair: Codable {
    var access: String
    var refresh: String
    var expires: Date
    var refreshDeadline: Date
    var attempted: Date?
    // Local authorization identity survives refresh, but a new scan creates a new grant.
    var grant:UUID? = UUID()
}
protocol TokenVault {
    func read() throws -> Pair?
    func store(_ value:Pair?) throws
}
#if canImport(Security)
private struct Keychain: TokenVault {
    let appID:String
    var query: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"ClipFlow.115",
         kSecAttrAccount as String:appID]
    }
    let failure = Problem("无法使用钥匙串，请解锁设备后重试或重新授权。")
    func read() throws -> Pair? {
        var query = self.query
        query[kSecReturnData as String] = true
        var object: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary,&object)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = object as? Data else { throw failure }
        return try JSONDecoder().decode(Pair.self,from:data)
    }
    func store(_ value:Pair?) throws {
        guard let value else {
            let status = SecItemDelete(query as CFDictionary)
            guard [errSecSuccess,errSecItemNotFound].contains(status) else { throw failure }
            return
        }
        let attributes: [String:Any] = [kSecValueData as String:try JSONEncoder().encode(value),
            kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemUpdate(query as CFDictionary,attributes as CFDictionary)
        if status == errSecItemNotFound {
            guard SecItemAdd(query.merging(attributes){ _,x in x } as CFDictionary,nil) == errSecSuccess else { throw failure }
        } else if status != errSecSuccess { throw failure }
    }
}
#endif

typealias JSON = [String:Any]
extension Dictionary where Key == String, Value == Any {
    func str(_ key:String) -> String { self[key] as? String ?? (self[key] as? NSNumber)?.stringValue ?? "" }
    func int(_ key:String) -> Int? { Int(str(key)) }
    func required(_ key:String) throws -> String {
        guard let s = str(key).blankNil else { throw Problem("115 返回数据不完整，请重试或检查接口权限。") }
        return s
    }
    var payload:JSON { self["data"] as? JSON ?? [:] }
}
struct Rejected:LocalizedError {
    var code:Int
    var errorDescription:String? { "115 请求未通过（\(code)），请检查权限、目录或重新授权。" }
}
func escaped(_ value:String) -> String {
    value.addingPercentEncoding(withAllowedCharacters:CharacterSet(charactersIn:"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")) ?? ""
}

func form(_ http:Transport, _ endpoint:String, _ fields:[String:String], get:Bool = false, token:String? = nil) async throws -> JSON {
    let values = fields.keys.sorted().map { escaped($0) + "=" + escaped(fields[$0]!) }.joined(separator:"&")
    guard let url = URL(string:endpoint + (get && !values.isEmpty ? "?" + values : "")) else { throw BundleIO.invalid }
    var request = URLRequest(url:url,timeoutInterval:55)
    if !get {
        request.httpMethod = "POST"
        request.httpBody = Data(values.utf8)
        request.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
    }
    request.setValue("ClipFlow/1.0",forHTTPHeaderField:"User-Agent")
    if let token { request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization") }
    let reply = try await http.send(request)
    guard let json = try? JSONSerialization.jsonObject(with:reply.body) as? JSON else { throw Rejected(code:reply.status) }
    guard (200...299).contains(reply.status), json.int("state") == 1 else { throw Rejected(code:json.int("code") ?? reply.status) }
    return json
}
public struct QRChallenge {
    public let qr:String
    fileprivate let uid:String
    fileprivate let sign:String
    fileprivate let time:String
    fileprivate let verifier:String
    fileprivate let binding:UUID
}
public actor OAuth115 {
    private let appID:String
    private let vault:TokenVault
    let http:Transport
    private var pending: Task<Pair,Error>?
    private var generation = UUID()
    private var challenge: UUID?
    private let signIn = Problem("请在设置中重新授权 115。")
    static let passport = "https://passportapi.115.com/open/"
    #if canImport(Security)
    public init(appID:String) {
        self.appID = appID
        vault = Keychain(appID:appID)
        http = HTTPS()
    }
    #endif
    init(appID:String,vault:TokenVault,http:Transport) {
        self.appID = appID
        self.vault = vault
        self.http = http
    }
    @TaskLocal static var requiredGrant:UUID?
    public func grantID() throws -> UUID {
        guard let pair = try vault.read(), pair.refreshDeadline > Date(), let id = pair.grant else { throw signIn }
        return id
    }
    public func connected() throws -> Bool {
        try vault.read().map { $0.refreshDeadline > Date() && $0.grant != nil } ?? false
    }
    private func checkGrant() throws {
        try Task.checkCancellation()
        if let required = Self.requiredGrant, try grantID() != required {
            throw Problem("授权已更换。为避免传到其他账号，请确认目录并从资料库重新排队。")
        }
    }
    public func forget() throws {
        challenge = nil
        generation = UUID()
        pending?.cancel()
        pending = nil
        try vault.store(nil)
    }
    static func urlSafe(_ data:Data) -> String {
        data.base64EncodedString().replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
    }
    public func begin() async throws -> QRChallenge {
        guard !appID.isEmpty else { throw Problem("尚未配置审核通过的 115 AppID。") }
        let id = UUID()
        challenge = id
        let verifier = Self.urlSafe(Data((0..<48).map { _ in UInt8.random(in:0...255) }))
        let hash = Self.urlSafe(Data(SHA256.hash(data:Data(verifier.utf8))))
        let response = try await form(http,Self.passport+"authDeviceCode",[
            "client_id":appID,"code_challenge":hash,"code_challenge_method":"sha256"]).payload
        guard challenge == id else { throw CancellationError() }
        return try QRChallenge(qr:response.required("qrcode"),uid:response.required("uid"),sign:response.required("sign"),
                               time:response.required("time"),verifier:verifier,binding:id)
    }
    public func wait(_ qr:QRChallenge, scanned:@Sendable () async -> Void) async throws {
        let start = Date()
        while Date().timeIntervalSince(start) < 300 {
            try Task.checkCancellation()
            guard challenge == qr.binding else { throw CancellationError() }
            let result:JSON
            do {
                result = try await form(http,"https://qrcodeapi.115.com/get/status/",[
                    "uid":qr.uid,"time":qr.time,"sign":qr.sign], get:true)
            } catch let error as URLError where error.code == .timedOut { continue }
            catch is Rejected { throw Problem("二维码已失效或授权已取消，请重新发起。") }
            if result.payload.int("status") == 2 {
                try Task.checkCancellation()
                guard challenge == qr.binding else { throw CancellationError() }
                let response = try await form(http,Self.passport+"deviceCodeToToken",[
                    "uid":qr.uid,"code_verifier":qr.verifier])
                try Task.checkCancellation()
                guard challenge == qr.binding else { throw CancellationError() }
                let pair = try Self.parse(response.payload,deadline:Calendar(identifier:.gregorian).date(byAdding:.year,value:1,to:Date())!)
                generation = UUID()
                pending?.cancel()
                pending = nil
                try vault.store(pair)
                challenge = nil
                return
            }
            if result.payload.int("status") == 1 { await scanned() }
            try await Task.sleep(nanoseconds:1_000_000_000)
        }
        throw Problem("已停止等待，请重新发起扫码。")
    }
    static func parse(_ json:JSON, deadline:Date) throws -> Pair {
        guard let life = json.int("expires_in"), life > 0 else { throw Problem("授权有效期无效，请重新授权。") }
        return try Pair(access:json.required("access_token"),refresh:json.required("refresh_token"),
                        expires:Date().addingTimeInterval(Double(life)),refreshDeadline:deadline)
    }
    func access(rejecting stale:String? = nil) async throws -> String {
        if let pending { return try await pending.value.access }
        guard var previous = try vault.read(), previous.refreshDeadline > Date() else { throw signIn }
        if previous.expires.timeIntervalSinceNow > 90 && previous.access != stale { return previous.access }
        if let time = previous.attempted, Date().timeIntervalSince(time) < 60 { throw Problem("请等一分钟再尝试刷新授权。") }
        previous.attempted = Date()
        try vault.store(previous)
        let epoch = UUID()
        generation = epoch
        let task = Task<Pair,Error> {
            defer { if self.generation == epoch { self.pending = nil } }
            do {
                let json = try await form(self.http,Self.passport+"refreshToken",["refresh_token":previous.refresh])
                guard self.generation == epoch else { throw CancellationError() }
                var pair = try Self.parse(json.payload,deadline:previous.refreshDeadline)
                pair.attempted = previous.attempted
                pair.grant = previous.grant
                try self.vault.store(pair)
                return pair
            } catch let error as Rejected where [40140116,40140119,40140120,40140137].contains(error.code) {
                if self.generation == epoch { try self.vault.store(nil) }
                throw self.signIn
            }
        }
        pending = task
        return try await task.value.access
    }
    func api(_ route:String, _ fields:[String:String], get:Bool = false) async throws -> JSON {
        let url = "https://proapi.115.com/open/" + route
        try checkGrant()
        let bearer = try await access()
        try checkGrant()
        do { return try await form(http,url,fields,get:get,token:bearer) }
        catch let error as Rejected where [40140125,40140126].contains(error.code) {
            try checkGrant()
            let replacement = try await access(rejecting:bearer)
            try checkGrant()
            return try await form(http,url,fields,get:get,token:replacement)
        }
    }
}
