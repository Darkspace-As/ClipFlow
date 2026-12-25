import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import XCTest
import Intake
@testable import ClipCore

private final class MemoryVault:TokenVault {
    var value:Pair? = Pair(access:"fixture",refresh:"prior",expires:.distantPast,refreshDeadline:.distantFuture)
    func read() throws -> Pair? { value }
    func store(_ value:Pair?) throws { self.value = value }
}
private actor ScriptedHTTP:Transport {
    var requests:[URLRequest] = []
    var terminal = false
    var interrupt = true
    func expire() { terminal = true }
    func send(_ request:URLRequest) async throws -> Reply {
        requests.append(request)
        func json(_ data:JSON) throws -> Reply {
            Reply(body:try JSONSerialization.data(withJSONObject:["state":1,"data":data]))
        }
        let url = try XCTUnwrap(request.url)
        switch url.lastPathComponent {
        case "refreshToken","deviceCodeToToken":
            try await Task.sleep(nanoseconds:25_000_000)
            if terminal { return Reply(body:Data(#"{"state":0,"code":40140137}"#.utf8)) }
            return try json(["access_token":"second","refresh_token":"rotated","expires_in":7200])
        case "authDeviceCode": return try json(["uid":"code","time":1234,"sign":"nonce","qrcode":"test-only"])
        case "status": return try json(["status":2])
        case "init","resume":
            return try json(["status":1,"pick_code":"handle","bucket":"test","object":"box/input",
                             "endpoint":"https://example.115.com",
                             "callback":["callback":"{}","callback_var":"{}"]])
        case "get_token":
            return try json(["AccessKeyId":"id","AccessKeySecret":"fixture","SecurityToken":"token",
                             "transfer_config":["rate":1048576]])
        case "input":
            XCTAssertEqual(url.host,"example.115.com")
            XCTAssertTrue(request.value(forHTTPHeaderField:"Authorization")?.hasPrefix("OSS ") == true)
            if url.query == "uploads" { return Reply(body:Data("<UploadId>session</UploadId>".utf8)) }
            if url.query?.hasPrefix("partNumber=2") == true && interrupt { interrupt = false; throw URLError(.networkConnectionLost) }
            if request.httpMethod == "PUT" { XCTAssertEqual(request.value(forHTTPHeaderField:"x-oss-traffic-limit"),"8388608") }
            if url.query == "uploadId=session" || url.query == nil { XCTAssertNotNil(request.value(forHTTPHeaderField:"x-oss-callback")) }
            return Reply(body:Data(),headers:["etag":"\"ABC\""])
        default: throw Problem("unexpected request")
        }
    }
}

private final class FakeStorage:Storage {
    let root:URL
    var uploads:[String] = []
    var grant = UUID()
    func grantID() async throws -> UUID? { grant }
    var interrupt = true
    init(_ root:URL) { self.root = root }
    func list(_ parent:String) async throws -> [Remote] {
        let folder = root.at(parent)
        try folder.mkdir()
        return try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil).map { file in
            let directory = file.hasDirectoryPath
            return try Remote(id:parent+"/"+file.lastPathComponent,name:file.lastPathComponent,folder:directory,pick:"",
                              sha1:directory ? "" : file.digest(Insecure.SHA1.self).uppercased(),
                              size:directory ? 0 : file.bytes,complete:true)
        }
    }
    func create(_ name:String,in parent:String) async throws -> String {
        try root.at(parent).at(name).mkdir()
        return parent+"/"+name
    }
    func upload(_ file:URL,to parent:String,from state:Transfer,checkpoint:(Transfer) throws -> Void) async throws {
        uploads.append(file.lastPathComponent)
        try checkpoint(Transfer(pick:"session",bytes:5))
        try fm.copyItem(at:file,to:root.at(parent).at(file.lastPathComponent))
        if interrupt { interrupt = false; throw URLError(.networkConnectionLost) }
    }
    func download(_ remote:Remote,to file:URL) async throws { try fm.copyItem(at:root.at(remote.id),to:file) }
}

final class DriveTests:XCTestCase {
    let root = fm.temporaryDirectory.at(UUID().uuidString)
    override func setUpWithError() throws { try root.mkdir() }
    override func tearDownWithError() throws { try fm.removeItem(at:root) }

    func testRotation() async throws {
        let vault = MemoryVault(), http = ScriptedHTTP()
        let auth = OAuth115(appID:"test",vault:vault,http:http)
        try await withThrowingTaskGroup(of:String.self) { group in
            for _ in 0..<25 { group.addTask { try await auth.access() } }
            for try await access in group { XCTAssertEqual(access,"second") }
        }
        let count = await http.requests.count
        XCTAssertEqual(count,1)
        XCTAssertEqual(vault.value?.refresh,"rotated")
        let originalGrant = try await auth.grantID()
        let newActor = OAuth115(appID:"test",vault:vault,http:http)
        let restoredGrant = try await newActor.grantID()
        XCTAssertEqual(originalGrant,restoredGrant)
        let token = try await newActor.access(rejecting:"fixture")
        XCTAssertEqual(token,"second")
    }
    func testTerminal() async {
        let vault = MemoryVault(), http = ScriptedHTTP()
        await http.expire()
        let auth = OAuth115(appID:"test",vault:vault,http:http)
        for _ in 0..<2 {
            do { _ = try await auth.access(); XCTFail() } catch {}
        }
        XCTAssertNil(vault.value)
        let count = await http.requests.count
        XCTAssertEqual(count,1)
    }
    func testBinding() async throws {
        let vault = MemoryVault(), http = ScriptedHTTP()
        let auth = OAuth115(appID:"test",vault:vault,http:http)
        let qr = try await auth.begin()
        try await auth.wait(qr,scanned:{})
        let calls = await http.requests
        XCTAssertEqual(calls.count,3)
        let body = String(decoding:try XCTUnwrap(calls.last?.httpBody),as:UTF8.self)
        let fields = URLComponents(string:"https://test.invalid/?"+body)?.queryItems
        let verifier = try XCTUnwrap(fields?.first(where:{ $0.name == "code_verifier" })?.value)
        let digest = OAuth115.urlSafe(Data(SHA256.hash(data:Data(verifier.utf8))))
        let request = String(decoding:try XCTUnwrap(calls.first?.httpBody),as:UTF8.self)
        XCTAssertTrue(request.contains("code_challenge="+digest))
        XCTAssertTrue(request.contains("code_challenge_method=sha256"))
        XCTAssertEqual(calls[1].url?.query,"sign=nonce&time=1234&uid=code")
        XCTAssertTrue(body.contains("uid=code"))
    }
    func testResumeAndSmallObject() async throws {
        let http = ScriptedHTTP(), vault = MemoryVault()
        let drive = Drive115(auth:OAuth115(appID:"test",vault:vault,http:http))
        let file = root.at("input.zip")
        try Data("abc".utf8).write(to:file)
        XCTAssertEqual(try Drive115.proof(file,check:"0-2"),"A9993E364706816ABA3E25717850C26C9CD0D89D")
        XCTAssertThrowsError(try Drive115.proof(file,check:"0-3"))
        try await drive.upload(file,to:"0",from:Transfer()){ _ in }
        try Data(repeating:7,count:9 << 20).write(to:file)
        XCTAssertEqual(try file.bytes,9 << 20,"Replacing contents must invalidate the previous byte count")
        var saved = Transfer()
        do {
            try await drive.upload(file,to:"0",from:Transfer()){ saved = $0 }
            XCTFail()
        } catch is URLError {}
        XCTAssertEqual(saved.tags,[1:"ABC"])
        XCTAssertEqual(saved.bytes,8 << 20)
        let resumed = saved
        try await drive.upload(file,to:"0",from:resumed){ saved = $0 }
        XCTAssertEqual(saved.bytes,9 << 20)
        let calls = await http.requests
        XCTAssertEqual(calls.filter { $0.url?.query?.hasPrefix("partNumber=1") == true }.count,1)
        XCTAssertEqual(calls.filter { $0.url?.lastPathComponent == "resume" }.count,1)
    }

    func testFinishLastConflictAndReadback() async throws {
        let storage = FakeStorage(root.at("remote"))
        let clip = Clip()
        let archive = root.at("archive")
        try BundleIO.write(clip,files:root,to:archive)
        let zip = root.at("local.zip")
        try BundleIO.zip(archive,to:zip)
        let job = try await Outbox(root:root,storage:storage).enqueue(clip,archive:zip,parent:"0")
        let first = Outbox(root:root,storage:storage)
        do { try await first.run(job.id); XCTFail() } catch is URLError {}
        let second = Outbox(root:root,storage:storage)
        let resumed = try await second.jobs()
        XCTAssertEqual(resumed.first?.bytes,5)
        XCTAssertEqual(storage.uploads,["ClipFlow.zip"])
        try await second.run(job.id)
        XCTAssertEqual(storage.uploads,["ClipFlow.zip","complete.json"])
        let fresh = Library(inbox:Inbox(root:root.at("fresh")))
        let c = try await second.verify(job.id,into:fresh)
        XCTAssertEqual(c.id,clip.id)
        let list = try await second.jobs()
        XCTAssertEqual(list.first?.state,.verified)
        XCTAssertFalse(fm.fileExists(atPath:root.at("Outbox").at(job.id.uuidString).at("ClipFlow.zip").path))
        _ = try await second.verify(job.id,into:fresh)
        let conflict = try await second.enqueue(clip,archive:zip,parent:"0")
        let dir = root.at("remote/0").at(conflict.remoteName)
        try dir.mkdir()
        try Data("unrelated".utf8).write(to:dir.at("ClipFlow.zip"))
        do { try await second.run(conflict.id); XCTFail() } catch {}
        XCTAssertEqual(storage.uploads.count,2)
    }
    func testIncrementalQueueRespectsGrantFolderAndPersonalEdits() async throws {
        let storage = FakeStorage(root.at("remote"))
        var clip = Clip()
        func package(_ value:Clip) throws -> URL {
            let dir = root.at(UUID().uuidString)
            try BundleIO.write(value,files:root,to:dir)
            let url = dir.appendingPathExtension("zip")
            try BundleIO.zip(dir,to:url)
            return url
        }
        let initial = try await Outbox(root:root,storage:storage).enqueue(clip,archive:package(clip),parent:"1",reuse:true)
        let box = Outbox(root:root,storage:storage)
        let same = try await box.enqueue(clip,archive:package(clip),parent:"1",reuse:true)
        XCTAssertEqual(same.id,initial.id)
        let other = try await box.enqueue(clip,archive:package(clip),parent:"2",reuse:true)
        XCTAssertNotEqual(other.id,initial.id)
        clip.personal.notes = "后来补充"
        let changed = try await box.enqueue(clip,archive:package(clip),parent:"1",reuse:true)
        XCTAssertNotEqual(changed.id,same.id)
        storage.grant = UUID()
        let switched = try await box.enqueue(clip,archive:package(clip),parent:"1",reuse:true)
        XCTAssertNotEqual(switched.id,changed.id)
        XCTAssertTrue(storage.uploads.isEmpty)
    }

    func testNewGrantCannotResumePreviousUpload() async throws {
        let storage = FakeStorage(root.at("remote"))
        let outbox = Outbox(root:root,storage:storage)
        let clip = Clip(), archive = root.at("snapshot"), zip = root.at("pending.zip")
        try BundleIO.write(clip,files:root,to:archive)
        try BundleIO.zip(archive,to:zip)
        let job = try await outbox.enqueue(clip,archive:zip,parent:"0")
        storage.grant = UUID()
        do { try await outbox.run(job.id); XCTFail("must not transfer after reauthorization") }
        catch let problem as Problem { XCTAssertTrue(problem.message.contains("上一次授权")) }
        XCTAssertTrue(storage.uploads.isEmpty)
        XCTAssertFalse(fm.fileExists(atPath:storage.root.path))
    }
}
