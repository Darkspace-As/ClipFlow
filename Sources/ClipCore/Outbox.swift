import Foundation
import Intake
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

public enum CloudState:String,Codable {
    case queued = "115 待上传", partial = "部分上传", sent = "云端已提交", verified = "取回已核验", paused = "已暂停"
}
public struct Job:Codable, Identifiable {
    public var id = UUID()
    public var snapshot:UUID
    public var title:String
    public var parent:String
    var grant:UUID?
    // The validated manifest includes content, personal edits and every asset hash.
    // A ZIP container may have different timestamps after an unchanged re-export.
    var manifestHash:String?
    public var state = CloudState.queued
    public var message:String?
    public var created = Date()
    var transfers:[String:Transfer] = [:]
    var done:[String] = []
    public var bytes:Int { transfers.values.map(\.bytes).reduce(0,+) }
    public var count:Int { done.count }
    public var remoteName:String { "ClipFlow-" + id.uuidString }
}
struct Seal:Codable {
    var version = 1
    var snapshot:UUID
    var package:Record
}

public actor Outbox {
    private let storage:Storage
    private let root:URL
    private var active:UUID?
    private let zip = "ClipFlow.zip"
    private let seal = "complete.json"
    public init(root:URL,drive:Drive115) { self.root = root.at("Outbox"); storage = drive }
    init(root:URL,storage:Storage) { self.root = root.at("Outbox"); self.storage = storage }
    private func path(_ id:UUID) -> URL { root.at(id.uuidString) }
    private func record(_ job:Job) throws { try job.persist(to:path(job.id).at("job.json")) }
    public func jobs() throws -> [Job] {
        try root.mkdir()
        return try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
            .filter { UUID(uuidString:$0.lastPathComponent) != nil }
            .map { try $0.at("job.json").read(Job.self) }.sorted { $0.created > $1.created }
    }

    /// Freeze the exported bytes once. Each job has its own never-reused remote directory.
    @discardableResult public func enqueue(_ clip:Clip, archive:URL, parent:String, expectedGrant:UUID? = nil,
                                           reuse:Bool = false) async throws -> Job {
        let grant = try await storage.grantID()
        guard expectedGrant == nil || grant == expectedGrant else { throw changedGrant }
        var job = Job(snapshot:clip.id,title:clip.title,parent:parent,grant:grant)
        let temp = root.at("." + job.id.uuidString)
        try temp.mkdir()
        defer { try? fm.removeItem(at:temp) }
        try fm.copyItem(at:archive,to:temp.at(zip))
        let unpacked = temp.at("check")
        let saved = try BundleIO.unpack(temp.at(zip),to:unpacked)
        guard saved.id == clip.id else { throw BundleIO.invalid }
        try Task.checkCancellation()
        let hash = try unpacked.at("manifest.json").digest(SHA256.self)
        job.manifestHash = hash
        if reuse, let previous = try jobs().first(where:{
            $0.grant == grant && $0.parent == parent && $0.snapshot == clip.id && $0.manifestHash == hash
        }) {
            // A broken local queue entry must not suppress a valid new archive.
            if previous.state == .sent || previous.state == .verified { return previous }
            let dir = path(previous.id)
            if let marker = try? dir.at(seal).read(Seal.self), marker.snapshot == clip.id,
               marker.package == (try? Record(zip,in:dir)) { return previous }
        }
        try fm.removeItem(at:unpacked)
        try Seal(snapshot:clip.id,package:Record(zip,in:temp)).persist(to:temp.at(seal))
        try job.persist(to:temp.at("job.json"))
        try fm.moveItem(at:temp,to:path(job.id))
        return job
    }
    private let conflict = Problem("云端存在冲突或未完成的文件。请检查目录后重试，或另建归档。")
    private let changedGrant = Problem("此任务来自上一次授权。请确认当前目录，并从资料库重新排队。")
    private func find(_ name:String, in list:[Remote]) throws -> Remote? {
        let matches = list.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        guard matches.count <= 1 else { throw conflict }
        return matches.first
    }
    private func folder(_ job:Job, create:Bool) async throws -> String {
        if let dir = try await find(job.remoteName,in:storage.list(job.parent)) {
            guard dir.folder else { throw conflict }
            return dir.id
        }
        guard create else { throw Problem("找不到云端归档，请检查所选目录。") }
        return try await storage.create(job.remoteName,in:job.parent)
    }
    public func run(_ id:UUID) async throws {
        guard active == nil else { throw Problem("正在执行其他网盘任务。") }
        active = id
        defer { active = nil }
        let job = try path(id).at("job.json").read(Job.self)
        guard try await storage.grantID() == job.grant else { throw changedGrant }
        try await OAuth115.$requiredGrant.withValue(job.grant) { try await transfer(job) }
    }
    private func transfer(_ original:Job) async throws {
        var job = original
        let local = path(job.id)
        guard ![.sent,.verified].contains(job.state) else { return }
        do {
            let marker = try local.at(seal).read(Seal.self)
            guard try marker.package == Record(zip,in:local), marker.snapshot == job.snapshot else { throw BundleIO.invalid }
            let remote = try await folder(job,create:true)
            job.message = nil
            job.state = .partial
            try record(job)
            for name in [zip,seal] {
                try Task.checkCancellation()
                let file = local.at(name)
                let size = try file.bytes
                let sha = try file.digest(Insecure.SHA1.self).uppercased()
                var entry = try await find(name,in:storage.list(remote))
                if entry == nil || (entry?.complete == false && entry?.pick == job.transfers[name]?.pick) {
                    try await storage.upload(file,to:remote,from:job.transfers[name] ?? Transfer()) { state in
                        job.transfers[name] = state
                        try self.record(job)
                    }
                    entry = try await find(name,in:storage.list(remote))
                }
                guard let entry, entry.complete, !entry.folder, entry.size == size, entry.sha1 == sha else { throw conflict }
                if !job.done.contains(name) { job.done.append(name) }
                try record(job)
            }
            job.state = .sent
            try record(job)
        } catch {
            if Task.isCancelled { job.state = .paused; job.message = "已暂停，可继续上传。" }
            else { job.message = (error as? Problem)?.message ?? (error as? Rejected)?.errorDescription ?? "传输中断，请检查网络后重试。" }
            try record(job)
            throw error
        }
    }

    /// Also works on a fresh device using only the selected remote directory.
    public func recover(folder:String,into library:Library) async throws -> Clip {
        let grant = try await storage.grantID()
        return try await OAuth115.$requiredGrant.withValue(grant) {
            try await restore(folder:folder,into:library,expected:nil)
        }
    }
    private func restore(folder:String,into library:Library,expected:Seal?) async throws -> Clip {
        let files = try await storage.list(folder)
        guard let mark = try find(seal,in:files), mark.size <= 8192, let bundle = try find(zip,in:files),
              bundle.size <= 900 << 20 else { throw Problem("云端缺少完成标记或归档，暂时无法取回。") }
        let temp = fm.temporaryDirectory.at(UUID().uuidString)
        try temp.mkdir()
        defer { try? fm.removeItem(at:temp) }
        try await storage.download(mark,to:temp.at(seal))
        let info = try temp.at(seal).read(Seal.self)
        guard info.version == 1, info.package.path == zip, info.package.size == bundle.size,
              expected == nil || (info.snapshot == expected?.snapshot && info.package == expected?.package)
        else { throw BundleIO.invalid }
        try await storage.download(bundle,to:temp.at(zip))
        guard try Record(zip,in:temp) == info.package else { throw BundleIO.invalid }
        let fresh = Library(inbox:Inbox(root:temp.at("Fresh")))
        let clip = try await fresh.restore(temp.at(zip))
        guard clip.id == info.snapshot else { throw BundleIO.invalid }
        let reopened = try await fresh.entries()
        guard reopened.first?.id == clip.id else { throw BundleIO.invalid }
        return try await library.restore(fresh.saved(clip.id))
    }
    public func verify(_ id:UUID,into library:Library) async throws -> Clip {
        guard active == nil else { throw Problem("正在执行其他网盘任务。") }
        active = id
        defer { active = nil }
        var job = try path(id).at("job.json").read(Job.self)
        guard [.sent,.verified].contains(job.state) else { throw conflict }
        guard try await storage.grantID() == job.grant else { throw changedGrant }
        let marker = try path(id).at(seal).read(Seal.self)
        guard marker.snapshot == job.snapshot else { throw BundleIO.invalid }
        let clip = try await OAuth115.$requiredGrant.withValue(job.grant) {
            let remote = try await folder(job,create:false)
            return try await restore(folder:remote,into:library,expected:marker)
        }
        job.state = .verified
        job.transfers.removeAll()
        try record(job)
        // Only the frozen upload copy is disposable once a verified local import exists.
        try? fm.removeItem(at:path(id).at(zip))
        return clip
    }
}
