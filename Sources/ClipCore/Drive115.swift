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

public struct Remote: Codable, Identifiable {
    public let id:String
    public let name:String
    public let folder:Bool
    let pick:String
    let sha1:String
    let size:Int
    let complete:Bool
}

struct Transfer: Codable {
    var pick = ""
    var object = ""
    var bucket = ""
    var uploadID = ""
    var tags: [Int:String] = [:]
    var bytes = 0
}
protocol Storage {
    func grantID() async throws -> UUID?
    func list(_ parent:String) async throws -> [Remote]
    func create(_ name:String,in parent:String) async throws -> String
    func upload(_ file:URL,to parent:String,from state:Transfer,checkpoint:(Transfer) throws -> Void) async throws
    func download(_ remote:Remote,to file:URL) async throws
}

public struct Drive115: Storage {
    let auth:OAuth115
    public init(auth:OAuth115) { self.auth = auth }
    func grantID() async throws -> UUID? { try await auth.grantID() }

    public func list(_ parent:String) async throws -> [Remote] {
        var results:[Remote] = [], ids = Set<String>()
        while results.count < 50_000 {
            try Task.checkCancellation()
            let response = try await auth.api("ufile/files",["cid":parent,"offset":String(results.count),
                "limit":"500","show_dir":"1","cur":"1","stdir":"1","o":"file_name","asc":"1"],get:true)
            guard let files = response["data"] as? [JSON] else { throw Problem("无法读取目录，请更换目录或重新授权。") }
            for entry in files {
                let id = try entry.required("fid")
                guard ids.insert(id).inserted else { throw Problem("目录发生变化，请重新载入。") }
                results.append(Remote(id:id,name:try entry.required("fn"),folder:entry.str("fc") == "0",
                    pick:entry.str("pc"),sha1:entry.str("sha1").uppercased(),size:entry.int("fs") ?? 0,
                    complete:entry.str("fta") == "1"))
            }
            if let count = response.int("count"), results.count >= count { return results }
            if files.isEmpty || (response["count"] == nil && files.count < 500) { return results }
        }
        throw Problem("目录过大，请选择较小的专用目录。")
    }
    public func create(_ name:String,in parent:String) async throws -> String {
        guard name.blankNil != nil, name.count <= 255, !name.contains("/") else { throw Problem("请输入有效文件夹名称。") }
        return try await auth.api("folder/add",["pid":parent,"file_name":name]).payload.required("file_id")
    }
    func download(_ remote:Remote,to file:URL) async throws {
        guard remote.complete, !remote.pick.isEmpty, remote.size > 0, remote.size <= 900 << 20 else { throw BundleIO.invalid }
        let reply = try await auth.api("ufile/downurl",["pick_code":remote.pick])
        guard let item = reply.payload[remote.id] as? JSON, let address = item["url"] as? JSON,
              let url = URL(string:address.str("url")), url.scheme == "https", url.web,
              item.int("file_size") == remote.size else { throw Problem("未返回安全下载地址，请检查文件权限。") }
        var request = URLRequest(url:url,timeoutInterval:120)
        request.setValue("ClipFlow/1.0",forHTTPHeaderField:"User-Agent")
        let client = await auth.http
        if let transport = client as? HTTPS {
            let session = URLSession(configuration:.ephemeral,delegate:transport,delegateQueue:nil)
            defer { session.invalidateAndCancel() }
            let (url,response) = try await session.download(for:request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("取回失败，请重新获取下载地址。") }
            try fm.moveItem(at:url,to:file)
        } else {
            let reply = try await client.send(request)
            guard reply.status == 200 else { throw BundleIO.invalid }
            try reply.body.write(to:file)
        }
        guard try file.bytes == remote.size, try file.digest(Insecure.SHA1.self).uppercased() == remote.sha1 else { throw BundleIO.invalid }
    }

    static func proof(_ file:URL, check:String) throws -> String {
        let bounds = check.split(separator:"-",omittingEmptySubsequences:false)
        guard bounds.count == 2, let a = Int(bounds[0]), let b = Int(bounds[1]), a >= 0, a <= b,
              try b < file.bytes else { throw Problem("上传校验区间无效，请重试。") }
        return try file.digest(Insecure.SHA1.self,range:a..<(b+1)).uppercased()
    }
    func upload(_ file:URL,to parent:String,from initial:Transfer,checkpoint:(Transfer) throws -> Void) async throws {
        let size = try file.bytes
        let hash = try file.digest(Insecure.SHA1.self).uppercased()
        var state = initial
        var fields = ["target":"U_1_"+parent,"file_size":String(size),"fileid":hash,"upload_v2":"1"]
        var schedule:JSON
        if state.pick.isEmpty {
            fields["file_name"] = file.lastPathComponent
            fields["preid"] = try file.digest(Insecure.SHA1.self,range:0..<min(size,128 << 10)).uppercased()
            schedule = try await auth.api("upload/init",fields).payload
            if [6,7,8].contains(schedule.int("status") ?? 0) {
                fields["sign_key"] = try schedule.required("sign_key")
                fields["sign_val"] = try Self.proof(file,check:schedule.required("sign_check"))
                schedule = try await auth.api("upload/init",fields).payload
            }
            if schedule.int("status") == 2 { return }
            guard schedule.int("status") == 1 else { throw Problem("上传调度失败，请检查目录和空间。") }
        } else {
            fields["pick_code"] = state.pick
            schedule = try await auth.api("upload/resume",fields).payload
        }
        let bucket = try schedule.required("bucket"), object = try schedule.required("object")
        if state.bucket != bucket || state.object != object { state = Transfer() }
        state.bucket = bucket
        state.object = object
        state.pick = try schedule.required("pick_code")
        try checkpoint(state)
        let temporary = try await auth.api("upload/get_token",["upload_v2":"1"],get:true).payload
        let oss = try await OSS(schedule:schedule,credentials:temporary,http:auth.http)
        let part = 8 << 20
        if size <= part {
            try Task.checkCancellation()
            _ = try await oss.send("PUT",data:Data(contentsOf:file),finish:true)
            return
        }
        if state.uploadID.isEmpty {
            let reply = try await oss.send("POST",query:"uploads")
            let xml = String(decoding:reply.body,as:UTF8.self)
            guard let match = xml.firstMatch(of:#/<UploadId>([A-Za-z0-9_+-]+)</UploadId>/#) else {
                throw Problem("未取得分片会话，请重试。")
            }
            state.uploadID = String(match.1)
            try checkpoint(state)
        }
        let handle = try FileHandle(forReadingFrom:file)
        defer { try? handle.close() }
        let count = (size + part - 1) / part
        for index in 1...count where state.tags[index] == nil {
            try Task.checkCancellation()
            let offset = (index-1) * part
            try handle.seek(toOffset:UInt64(offset))
            guard let data = try handle.read(upToCount:min(part,size-offset)), data.count == min(part,size-offset)
            else { throw Problem("无法读取本机分片，请核对归档。") }
            let reply = try await oss.send("PUT",query:"partNumber=\(index)&uploadId=\(state.uploadID)",data:data)
            guard let tag = reply.headers["etag"]?.trimmingCharacters(in:CharacterSet(charactersIn:"\"")),
                  tag.wholeMatch(of:#/[A-Za-z0-9-]+/#) != nil else { throw Problem("分片校验标记缺失，请重试。") }
            state.tags[index] = tag
            state.bytes += data.count
            try checkpoint(state)
        }
        try Task.checkCancellation()
        let parts = try (1...count).map { index -> String in
            guard let tag = state.tags[index] else { throw BundleIO.invalid }
            return "<Part><PartNumber>\(index)</PartNumber><ETag>\"\(tag)\"</ETag></Part>"
        }.joined()
        _ = try await oss.send("POST",query:"uploadId="+state.uploadID,
            data:Data("<CompleteMultipartUpload>\(parts)</CompleteMultipartUpload>".utf8),finish:true)
    }
}

/// OSS REST header authentication. The bucket belongs in the canonical resource only.
private struct OSS {
    let endpoint: URL
    let bucket:String, object:String, key:String, secret:String, token:String
    let callback:String, variables:String
    let rate:Int
    let http:Transport
    init(schedule:JSON,credentials:JSON,http:Transport) throws {
        guard let url = URL(string:schedule.str("endpoint")), url.scheme == "https", url.web,
              url.host?.hasSuffix(".115.com") == true, url.port == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/", let parameters = schedule["callback"] as? JSON
        else { throw Problem("115 未分配受支持的 HTTPS 上传地址。") }
        endpoint = url
        object = try schedule.required("object")
        bucket = try schedule.required("bucket")
        guard !object.split(separator:"/").contains(".."), !object.hasPrefix("/") else { throw BundleIO.invalid }
        key = try credentials.required("AccessKeyId")
        secret = try credentials.required("AccessKeySecret")
        token = try credentials.required("SecurityToken")
        rate = (credentials["transfer_config"] as? JSON)?.int("rate") ?? 0
        guard rate == 0 || (102400...104857600).contains(rate) else { throw Problem("传输速率参数无效。") }
        callback = Data(try parameters.required("callback").utf8).base64EncodedString()
        variables = Data(try parameters.required("callback_var").utf8).base64EncodedString()
        self.http = http
    }
    func send(_ verb:String,query:String = "",data:Data? = nil,finish:Bool = false) async throws -> Reply {
        try Task.checkCancellation()
        let suffix = query.isEmpty ? "" : "?"+query
        let path = object.components(separatedBy:"/").map(escaped).joined(separator:"/")
        guard let url = URL(string:"https://"+(endpoint.host ?? "")+"/"+path+suffix) else { throw BundleIO.invalid }
        let date = DateFormatter()
        date.locale = Locale(identifier:"en_US_POSIX")
        date.timeZone = TimeZone(secondsFromGMT:0)
        date.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        let now = date.string(from:Date())
        var headers = ["x-oss-security-token":token]
        if finish {
            headers["x-oss-callback"] = callback
            headers["x-oss-callback-var"] = variables
        }
        if rate > 0 && verb == "PUT" { headers["x-oss-traffic-limit"] = String(rate*8) }
        let meta = headers.keys.sorted().map { $0+":"+(headers[$0] ?? "")+"\n" }.joined()
        let type = verb == "PUT" ? "application/octet-stream" : "application/xml"
        let canonical = "\(verb)\n\n\(type)\n\(now)\n\(meta)/\(bucket)/\(object)\(suffix)"
        let signed = HMAC<Insecure.SHA1>.authenticationCode(for:Data(canonical.utf8),using:SymmetricKey(data:Data(secret.utf8)))
        var request = URLRequest(url:url,timeoutInterval:180)
        request.httpMethod = verb
        request.httpBody = data
        request.allHTTPHeaderFields = headers
        request.setValue(type,forHTTPHeaderField:"Content-Type")
        request.setValue(now,forHTTPHeaderField:"Date")
        request.setValue("OSS \(key):"+Data(signed).base64EncodedString(),forHTTPHeaderField:"Authorization")
        let reply = try await http.send(request)
        guard (200...299).contains(reply.status) else { throw Problem("分片或回调失败，请重试续传，必要时重新排队。") }
        if finish, let obj = try? JSONSerialization.jsonObject(with:reply.body) as? JSON,
           obj.int("state") == 0 { throw Problem("网盘未确认上传，请重新查询。") }
        return reply
    }
}
