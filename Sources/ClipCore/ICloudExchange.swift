import Foundation
import Intake
#if canImport(Security)
import Security
#endif
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

public struct ICloudChange: Identifiable {
    public let id: String
    public let value: Personal
}

public struct ICloudConflict: Identifiable {
    public let id: UUID
    public let title: String
    public let local: Personal
    public let alternatives: [ICloudChange]

    public func resolve(using version: ICloudChange? = nil) -> ICloudResolution {
        ICloudResolution(item:id,local:local,heads:alternatives.map(\.id),chosen:version?.id)
    }
}

public struct ICloudResolution {
    fileprivate let item: UUID
    fileprivate let local: Personal
    fileprivate let heads: [String]
    fileprivate let chosen: String?
}

public struct ICloudDefinitionVersion: Identifiable {
    public let id: String
    public let entry: OrganizationEntry?
}

public struct ICloudDefinitionReview: Identifiable {
    public enum Reason { case divergent, nameInUse, deleted }
    public let id: UUID
    public let reason: Reason
    public let local: OrganizationEntry?
    public let versions: [ICloudDefinitionVersion]
    fileprivate let heads: [String]
    public func resolve(_ version:ICloudDefinitionVersion, rename:String? = nil) -> ICloudDefinitionChoice {
        ICloudDefinitionChoice(review:self,chosen:version.id,rename:rename)
    }
}

public struct ICloudDefinitionChoice {
    fileprivate let review: ICloudDefinitionReview
    fileprivate let chosen: String
    fileprivate let rename: String?
}

public struct ICloudReport {
    public fileprivate(set) var published = 0
    public fileprivate(set) var imported = 0
    public fileprivate(set) var edits = 0
    public fileprivate(set) var pending = 0
    public fileprivate(set) var unconfirmed = 0
    public fileprivate(set) var issues: [String] = []
    public fileprivate(set) var conflicts: [ICloudConflict] = []
    public fileprivate(set) var definitionUpdates = 0
    public fileprivate(set) var definitions: [ICloudDefinitionReview] = []
}

private func hash(_ data: Data) -> String {
    SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
}

private let damaged = Problem("文件校验失败或标识冲突，保留现有版本。")
private let changed = Problem("个人资料已有变化，请重新核对冲突版本。")
public struct ICloudAccountUnavailable: LocalizedError {
    public var errorDescription: String? { "iCloud 账号或容器不可用。请检查登录与签名，重新开启同步。" }
}
private let account = ICloudAccountUnavailable()
private struct AwaitingDownload: Error {}

#if canImport(Security)
// Opaque identity archives are *not* stable user identifiers. Bind a random
// grant to an identity, compare decoded objects, and keep the token device-only.
private struct CloudGrant: Codable {
    let consent: UUID
    let scope: UUID
    let identity: Data?
    static let live = NSCache<NSString,NSObject>()
    static let unavailable = Problem("无法核对本机钥匙串，请解锁后再试。")
    static func query(_ container:String) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:"ClipFlow.iCloudConsent",
         kSecAttrAccount as String:container]
    }
    static func read(_ container:String) throws -> CloudGrant? {
        var request = query(container)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary,&result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw unavailable }
        return try JSONDecoder().decode(Self.self,from:data)
    }
    func matches(_ token:NSObject) -> Bool {
        if let previous = Self.live.object(forKey:consent.uuidString as NSString) {
            return token.isEqual(previous)
        }
        guard let identity,
              let previous = try? NSKeyedUnarchiver.unarchivedObject(ofClasses:[
                type(of:token),NSString.self,NSNumber.self,NSData.self,NSUUID.self,NSDictionary.self,NSArray.self
              ],from:identity) else { return false }
        return token.isEqual(previous)
    }
    static func issue(_ token:NSObject, container:String) throws -> CloudGrant {
        let prior = try read(container)
        let stable = prior.flatMap { $0.matches(token) ? $0.scope : nil } ?? UUID()
        // The documented type guarantees NSCoding only. For a token without
        // secure coding, require renewed consent after process termination.
        let data: Data?
        if let secure = token as? NSSecureCoding, type(of:secure).supportsSecureCoding {
            data = try? NSKeyedArchiver.archivedData(withRootObject:token,requiringSecureCoding:true)
        } else { data = nil }
        let grant = CloudGrant(consent:UUID(),scope:stable,identity:data)
        let request = query(container)
        let values: [String:Any] = [kSecValueData as String:try JSONEncoder().encode(grant),
                                    kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemUpdate(request as CFDictionary,values as CFDictionary)
        if status == errSecItemNotFound {
            guard SecItemAdd(request.merging(values){ _,new in new } as CFDictionary,nil) == errSecSuccess else { throw unavailable }
        } else if status != errSecSuccess { throw unavailable }
        live.setObject(token,forKey:grant.consent.uuidString as NSString)
        return grant
    }
    static func validate(container:String, consent:String, token:NSObject) throws -> CloudGrant {
        guard let saved = try read(container), saved.consent.uuidString == consent, saved.matches(token) else {
            throw account
        }
        return saved
    }
}
#endif

private struct SyncFile {
    enum Kind: String { case base, web, edit, group }
    let kind: Kind
    let id: UUID
    let digest: String
    var name: String { "\(kind.rawValue)_\(id.uuidString)_\(digest)." + (kind == .edit || kind == .group ? "json" : "zip") }

    init(_ kind: Kind, _ id: UUID, _ digest: String) {
        self.kind = kind
        self.id = id
        self.digest = digest
    }
    init?(_ name: String) {
        let parts = (name as NSString).deletingPathExtension.components(separatedBy:"_")
        guard parts.count == 3, let kind = Kind(rawValue:parts[0]), let id = UUID(uuidString:parts[1]),
              parts[2].wholeMatch(of:#/[0-9a-f]{64}/#) != nil else { return nil }
        self.init(kind,id,parts[2])
        guard self.name == name else { return nil }
    }
}

// No mutable cloud index. Each event names all preceding heads it reconciles.
// Delivery out of order stops an item until its complete ancestry arrives.
private struct EditEvent: Codable {
    let device: UUID
    let item: UUID
    let identity: String
    let parents: [String]
    let value: Personal
}

// One history per stable definition ID. A nil value is an intentional removal
// of the definition alone. Parent records keep a recoverable prior version.
private struct DefinitionEvent: Codable {
    let device: UUID
    let id: UUID
    let parents: [String]
    let removed: Bool
    let value: OrganizationEntry?
}

private struct SyncLedger: Codable {
    var device = UUID()
    var sent: [UUID:[String]] = [:]
    var received: Set<UUID> = []
    var projections: [UUID:UUID] = [:]
    var anchors: [UUID:String] = [:]
    var definitionAnchors: [UUID:String]? = [:]
    var awaitingDefinitions: Set<UUID>?
    var definitionCheckpoint: String?
    var checkpoints: [UUID:String]? = [:]
    var installing: [UUID:String]? = [:]

    func outbound(_ personal: Personal) -> Personal {
        var value = personal
        if let id = value.bodySnapshot, let original = projections[id] { value.bodySnapshot = original }
        // Reading state, collection clocks and deletion stay local.
        value.trashedAt = nil
        value.readAt = nil
        value.firstCollectedAt = nil
        value.lastCollectedAt = nil
        return value
    }
}

private extension Asset {
    var cloudWebImage: Bool {
        guard role.picture, role != .screenshot, path != nil else { return false }
        return source != nil || [.avatar,.icon,.cover,.thumbnail,.comment].contains(role)
    }
}

private extension UUID {
    // Distinct, repeatable immutable projection. A later full transfer keeps the
    // partial version and the user's edits; identity mismatches are never replaced.
    var imageProjection: UUID {
        var value = uuid
        value.15 ^= 128
        return UUID(uuid:value)
    }
}

private extension Clip {
    func excludingWebImages() -> Clip {
        var copy = self
        copy.id = id.imageProjection
        for i in copy.assets.indices where copy.assets[i].cloudWebImage {
            guard let path = copy.assets[i].path else { continue }
            copy.markdown = copy.markdown.replacingOccurrences(of:"](\(path))",with:"]（网页图未随附）")
            copy.assets[i].path = nil
            copy.assets[i].size = nil
            copy.assets[i].result = .skipped
            copy.assets[i].failure = "此副本未随附网页图片"
        }
        copy.warnings.append("iCloud 精简副本。原设备与本机都开启网页图片同步后，可接收完整版本。")
        return copy
    }
}

private final class Exchange {
    let cloud: URL
    let local: URL
    let system: Bool
    let authorize: () throws -> Void
    var ledger: SyncLedger
    var files: [String:SyncFile] = [:]
    var report = ICloudReport()

    init(container:URL,local:URL,system:Bool,authorize:@escaping () throws -> Void) throws {
        self.cloud = container.at("ClipFlowSync-v1")
        self.local = local
        self.system = system
        self.authorize = authorize
        let file = local.at("Ledger.json")
        self.ledger = fm.fileExists(atPath:file.path) ? try file.read(SyncLedger.self) : SyncLedger()
        try local.mkdir()
        try save()
        try coordinated(cloud,writing:true) { folder in
            if !fm.fileExists(atPath:folder.path) {
                try fm.createDirectory(at:folder,withIntermediateDirectories:false)
            }
            guard try fm.attributesOfItem(atPath:folder.path)[.type] as? FileAttributeType == .typeDirectory else { throw damaged }
            for entry in try fm.contentsOfDirectory(atPath:folder.path) {
                // iCloud Drive can expose an undownloaded item as .<name>.icloud.
                let name = entry.hasPrefix(".") && entry.hasSuffix(".icloud") ? String(entry.dropFirst().dropLast(7)) : entry
                if let file = SyncFile(name) { files[name] = file }
            }
        }
    }

    func save() throws { try ledger.persist(to:local.at("Ledger.json")) }

    func remember(_ snapshot:UUID, file:SyncFile) {
        if snapshot != file.id { ledger.projections[snapshot] = file.id }
        ledger.received.insert(snapshot)
        ledger.installing?[snapshot] = nil
    }

    private func coordinated<T>(_ url:URL, writing:Bool, body:(URL) throws -> T) throws -> T {
        try Task.checkCancellation()
        try authorize()
        #if canImport(Darwin)
        if system {
            var result: Result<T,Error>?
            var error: NSError?
            let coordinator = NSFileCoordinator()
            func access(_ path: URL) {
                result = Result { try authorize(); return try body(path) }
            }
            if writing {
                coordinator.coordinate(writingItemAt:url,options:[],error:&error,byAccessor:access)
            } else {
                coordinator.coordinate(readingItemAt:url,options:[],error:&error,byAccessor:access)
            }
            if let error { throw error }
            guard let result else { throw account }
            return try result.get()
        }
        #endif
        return try body(url)
    }

    func read<T>(_ file: SyncFile, _ body: (URL) throws -> T) throws -> T {
        try authorize()
        let url = cloud.at(file.name)
        #if canImport(Darwin)
        if system {
            let info = try url.resourceValues(forKeys:[.ubiquitousItemHasUnresolvedConflictsKey,.ubiquitousItemDownloadingStatusKey])
            if info.ubiquitousItemHasUnresolvedConflicts == true { throw damaged }
            if let status = info.ubiquitousItemDownloadingStatus, status != .current {
                try fm.startDownloadingUbiquitousItem(at:url)
                throw AwaitingDownload()
            }
        }
        #endif
        return try coordinated(url,writing:false,body:body)
    }

    func publish(_ source:URL, as file:SyncFile) throws {
        if files[file.name] != nil { return }
        let written = try coordinated(cloud.at(file.name),writing:true) { target -> Bool in
            if fm.fileExists(atPath:target.path) { return false }
            let temp = target.deletingLastPathComponent().at(".pending-" + UUID().uuidString)
            try fm.copyItem(at:source,to:temp)
            defer { try? fm.removeItem(at:temp) }
            guard try temp.bytes == source.bytes, try temp.digest(SHA256.self) == source.digest(SHA256.self) else { throw damaged }
            try Task.checkCancellation()
            try authorize()
            try fm.moveItem(at:temp,to:target)
            return true
        }
        files[file.name] = file
        if written { report.published += 1 }
    }

    func countUnconfirmed(includeImages:Bool,definitions:Bool) throws {
        #if canImport(Darwin)
        guard system else { return }
        for file in files.values where (includeImages || file.kind != .web) && (definitions || file.kind != .group) {
            try authorize()
            try Task.checkCancellation()
            let state = try? cloud.at(file.name).resourceValues(forKeys:[.ubiquitousItemIsUploadedKey,.ubiquitousItemHasUnresolvedConflictsKey])
            if state?.ubiquitousItemIsUploaded != true || state?.ubiquitousItemHasUnresolvedConflicts == true {
                report.unconfirmed += 1
            }
        }
        #endif
    }

    func attempt(_ body: () throws -> Void) throws {
        do { try body() }
        catch is AwaitingDownload { report.pending += 1 }
        catch {
            try Task.checkCancellation()
            try authorize()
            report.issues.append(error.localizedDescription)
        }
    }

    func send(_ clip:Clip, from folder:URL, includeImages:Bool) throws {
        let known = ledger.sent[clip.id] ?? []
        if !known.isEmpty, known.allSatisfy({ files[$0] != nil }),
           !includeImages || !clip.assets.contains(where:\.cloudWebImage) || known.contains(where:{ files[$0]?.kind == .web }) { return }
        var original = try BundleIO.check(folder)
        guard clip.id == original.id, clip.item == original.item else { throw damaged }
        original.personal = Personal()
        let hasWeb = original.assets.contains(where:\.cloudWebImage)
        var names: [String] = []
        for kind in [SyncFile.Kind.base,.web] {
            if kind == .web && !(includeImages && hasWeb) { continue }
            let temporary = fm.temporaryDirectory.at(UUID().uuidString)
            defer { try? fm.removeItem(at:temporary) }
            let copy = kind == .base && hasWeb ? original.excludingWebImages() : original
            let bundle = temporary.at("content"), zip = temporary.at("content.zip")
            try BundleIO.write(copy,files:folder,to:bundle)
            let file = SyncFile(kind,clip.id,try Record("manifest.json",in:bundle).sha256)
            if files[file.name] == nil {
                try BundleIO.zip(bundle,to:zip)
                try publish(zip,as:file)
            }
            names.append(file.name)
        }
        ledger.sent[clip.id] = names
        try save()
    }

    func events(_ files: [SyncFile], for clip: Clip) throws -> [String:EditEvent] {
        var events: [String:EditEvent] = [:]
        for file in files {
            let event = try read(file) { url -> EditEvent in
                guard try url.bytes <= 24 << 20 else { throw damaged }
                let data = try Data(contentsOf:url)
                guard hash(data) == file.digest else { throw damaged }
                return try JSONDecoder().decode(EditEvent.self,from:data)
            }
            guard event.item == clip.item, event.identity == clip.identity,
                  event.value == ledger.outbound(event.value), !event.parents.contains(file.digest) else { throw damaged }
            events[file.digest] = event
        }
        return events
    }

    func append(_ value:Personal, for clip:Clip, parents:[String]) throws -> String {
        let event = EditEvent(device:ledger.device,item:clip.item,identity:clip.identity,parents:parents.sorted(),value:value)
        let temp = fm.temporaryDirectory.at(UUID().uuidString)
        defer { try? fm.removeItem(at:temp) }
        try event.persist(to:temp)
        guard try temp.bytes <= 24 << 20 else { throw damaged }
        let key = try temp.digest(SHA256.self)
        try publish(temp,as:SyncFile(.edit,clip.item,key))
        return key
    }
}

extension Library {
    private func receive(_ file:SyncFile, via exchange:Exchange, existing: [Clip]) throws -> Clip {
        let temp = fm.temporaryDirectory.at(UUID().uuidString)
        defer { try? fm.removeItem(at:temp) }
        let copy = try exchange.read(file) { try BundleIO.unpack($0,to:temp) }
        guard try Record("manifest.json",in:temp).sha256 == file.digest,
              copy.personal == Personal(), copy.id == file.id || copy.id == file.id.imageProjection,
              (file.kind == .web ? copy.id == file.id : !copy.assets.contains(where:\.cloudWebImage)) else { throw damaged }
        guard !existing.contains(where:{ $0.item != copy.item && $0.identity == copy.identity }) else {
            throw Problem("同一来源已在另一设备单独收藏，保留两边的资料，未自动合并。")
        }
        try Task.checkCancellation()
        try exchange.authorize()
        // A restart between the atomic restore and ledger publication must
        // never rebroadcast a downloaded projection as new local content.
        if exchange.ledger.installing == nil { exchange.ledger.installing = [:] }
        exchange.ledger.installing?[copy.id] = file.name
        try exchange.save()
        let added = try restore(temp)
        exchange.remember(added.id,file:file)
        try exchange.save()
        exchange.report.imported += 1
        return added
    }

    private func mergeEdits(_ versions:[Clip], files:[SyncFile], exchange:Exchange, decision:ICloudResolution?) throws {
        guard let clip = Clip.preferred(versions), !clip.isTrashed else { return }
        let local = exchange.ledger.outbound(clip.personal)
        let anchor = exchange.ledger.anchors[clip.item]
        let keys = Set(files.map(\.digest))
        // An unchanged, already verified set of immutable event IDs needs no
        // iCloud reads. Include the installed versions to detect image upgrades.
        func checkpoint(_ value:Personal, graph:Set<String>) throws -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys,.withoutEscapingSlashes]
            let ids = versions.map { $0.id.uuidString }.sorted().joined()
            return hash(Data((ids + "|" + graph.sorted().joined()).utf8) + (try encoder.encode(value)))
        }
        let prior = exchange.ledger.checkpoints?[clip.item]
        if decision?.item != clip.item, let prior, let anchor, keys.contains(anchor),
           try prior == checkpoint(local,graph:keys) { return }
        let events = try exchange.events(files,for:clip)
        let parents = Set(events.values.flatMap(\.parents))
        guard parents.isSubset(of:events.keys) else { throw AwaitingDownload() }
        let heads = Set(events.keys).subtracting(parents).sorted()
        let alternatives = heads.compactMap { key in events[key].map { ICloudChange(id:key,value:$0.value) } }
        var next: Personal
        var nextAnchor: String
        if let choice = decision, choice.item == clip.item {
            guard choice.heads == heads, choice.local == local else { throw changed }
            if let chosen = choice.chosen {
                guard heads.contains(chosen), let event = events[chosen] else { throw changed }
                next = event.value
            } else { next = local }
            nextAnchor = try exchange.append(next,for:clip,parents:heads)
        } else if events.isEmpty {
            if anchor != nil || (versions.allSatisfy({ exchange.ledger.received.contains($0.id) }) && local == Personal()) {
                throw AwaitingDownload()
            }
            next = local
            nextAnchor = try exchange.append(local,for:clip,parents:[])
        } else {
            if let anchor, events[anchor] == nil { throw AwaitingDownload() }
            guard let first = alternatives.first else { throw damaged }
            let uneditedArrival = anchor == nil && local == Personal() && versions.allSatisfy { exchange.ledger.received.contains($0.id) }
            let locallyChanged = !uneditedArrival && (anchor.flatMap { events[$0]?.value } != local)
            let matchingHead = alternatives.first(where:{ $0.value == local })
            if locallyChanged && matchingHead == nil {
                let branch = try exchange.append(local,for:clip,parents:anchor.map { [$0] } ?? [])
                if heads != anchor.map({ [$0] }) {
                    let all = (alternatives.filter { $0.id != anchor } + [ICloudChange(id:branch,value:local)]).sorted { $0.id < $1.id }
                    exchange.report.conflicts.append(ICloudConflict(id:clip.item,title:clip.displayTitle,local:local,alternatives:all))
                }
                next = local
                nextAnchor = branch
            } else if alternatives.allSatisfy({ $0.value == first.value }) {
                next = first.value
                nextAnchor = heads.count == 1 ? first.id : try exchange.append(next,for:clip,parents:heads)
            } else {
                exchange.report.conflicts.append(ICloudConflict(id:clip.item,title:clip.displayTitle,local:local,alternatives:alternatives))
                return
            }
        }

        // An edit received before its optional images was temporarily anchored
        // to the compact copy. Keep the exact edit when its full version arrives.
        let promote = next.bodySnapshot.map { desired in
            clip.personal.bodySnapshot != desired && versions.contains(where:{ $0.id == desired })
        } ?? false
        if next != local || promote {
            if let desired = next.bodySnapshot, !versions.contains(where:{ $0.id == desired }) {
                guard let version = versions.first(where:{ exchange.ledger.projections[$0.id] == desired }) else {
                    throw AwaitingDownload()
                }
                next.bodySnapshot = version.id
            }
            try exchange.authorize()
            try updatePersonal(clip.item) { current in
                guard exchange.ledger.outbound(current) == local else { throw changed }
                next.readAt = current.readAt
                next.trashedAt = current.trashedAt
                next.firstCollectedAt = current.firstCollectedAt
                next.lastCollectedAt = current.lastCollectedAt
                current = next
            }
            exchange.report.edits += 1
        }
        let unresolved = exchange.report.conflicts.last?.id == clip.item
        let mark = unresolved ? nil : try checkpoint(exchange.ledger.outbound(next),graph:keys.union([nextAnchor]))
        if anchor != nextAnchor || prior != mark {
            if exchange.ledger.checkpoints == nil { exchange.ledger.checkpoints = [:] }
            exchange.ledger.checkpoints?[clip.item] = mark
            exchange.ledger.anchors[clip.item] = nextAnchor
            try exchange.save()
        }
    }

    private func mergeDefinition(_ id:UUID, files:[SyncFile], exchange:Exchange, book:inout OrganizationBook,
                                 allowRemoval:Bool, decision:ICloudDefinitionChoice?) throws {
        let current = book.entries.first { $0.id == id }
        var events: [String:DefinitionEvent] = [:]
        for file in files {
            let event = try exchange.read(file) { url -> DefinitionEvent in
                guard try url.bytes <= 4 << 20 else { throw damaged }
                let data = try Data(contentsOf:url)
                guard hash(data) == file.digest else { throw damaged }
                return try JSONDecoder().decode(DefinitionEvent.self,from:data)
            }
            guard event.id == id, event.removed == (event.value == nil),
                  event.removed ? !event.parents.isEmpty : event.value?.id == id,
                  Set(event.parents).count == event.parents.count else { throw damaged }
            try event.value?.validate()
            events[file.digest] = event
        }
        let parents = Set(events.values.flatMap(\.parents))
        let anchor = exchange.ledger.definitionAnchors?[id]
        guard parents.isSubset(of:events.keys), anchor.map({ events[$0] != nil }) ?? true else {
            throw AwaitingDownload()
        }
        var heads = Set(events.keys).subtracting(parents).sorted()
        guard !heads.isEmpty || events.isEmpty else { throw damaged }
        func publish(_ entry:OrganizationEntry?, parents:[String]) throws -> String {
            let event = DefinitionEvent(device:exchange.ledger.device,id:id,parents:parents.sorted(),
                                        removed:entry == nil,value:entry)
            let temp = fm.temporaryDirectory.at(UUID().uuidString)
            defer { try? fm.removeItem(at:temp) }
            try event.persist(to:temp)
            guard try temp.bytes <= 4 << 20 else { throw damaged }
            let key = try temp.digest(SHA256.self)
            try exchange.publish(temp,as:SyncFile(.group,id,key))
            events[key] = event
            return key
        }
        func acknowledge(_ key:String) throws {
            let recovered = exchange.ledger.awaitingDefinitions?.remove(id) != nil
            guard recovered || exchange.ledger.definitionAnchors?[id] != key else { return }
            if exchange.ledger.definitionAnchors == nil { exchange.ledger.definitionAnchors = [:] }
            exchange.ledger.definitionAnchors?[id] = key
            try exchange.save()
        }
        func review(_ reason:ICloudDefinitionReview.Reason, _ keys:[String]) {
            let versions = keys.map { ICloudDefinitionVersion(id:$0,entry:events[$0]?.value) }
            let installed = book.entries.first { $0.id == id }
            exchange.report.definitions.append(ICloudDefinitionReview(id:id,reason:reason,local:installed,
                                                                      versions:versions,heads:heads))
        }

        let choice = decision?.review.id == id ? decision : nil
        var desired: OrganizationEntry?
        if let choice {
            guard choice.review.heads == heads, choice.review.local == current,
                  choice.review.versions.contains(where:{ $0.id == choice.chosen }),
                  let event = events[choice.chosen] else { throw changed }
            desired = event.value
            if let rename = choice.rename?.trimmingCharacters(in:.whitespacesAndNewlines), !rename.isEmpty {
                desired?.name = rename
            }
        } else {
            // Absence on a new device or a lost Organization.json cannot imply
            // mass deletion. Only a saved removal of a known entry can publish.
            let localChanged = anchor.map { events[$0]?.value != current } ?? (current != nil)
            if localChanged, current != nil || (anchor != nil && allowRemoval),
               !heads.contains(where:{ events[$0]?.value == current }) {
                let branch = try publish(current,parents:anchor.map { [$0] } ?? [])
                heads.removeAll { $0 == anchor }
                heads.append(branch)
                heads.sort()
                try acknowledge(branch)
            }
            guard let first = heads.first else { return }
            desired = events[first]?.value
            guard heads.allSatisfy({ events[$0]?.value == desired }) else {
                review(.divergent,heads)
                return
            }
        }
        var draft = book
        if let desired {
            if draft.entries.contains(where:{ $0.id != id && $0.kind == desired.kind &&
                $0.name.lowercased() == desired.name.lowercased() }) {
                review(.nameInUse,heads)
                return
            }
            try draft.put(desired)
        } else {
            draft.entries.removeAll { $0.id == id }
        }
        let next = choice != nil || heads.count > 1 ? try publish(desired,parents:heads) : heads[0]
        try exchange.authorize()
        if draft != book {
            book = try saveOrganization(draft)
            exchange.report.definitionUpdates += 1
        }
        try acknowledge(next)
        if desired == nil {
            heads = [next]
            var frontier = [next], visited = Set<String>()
            while !frontier.isEmpty {
                let prior = frontier.flatMap { events[$0]?.parents ?? [] }.filter { visited.insert($0).inserted }
                let available = prior.filter { events[$0]?.value != nil }
                if !available.isEmpty { review(.deleted,available); break }
                frontier = prior
            }
        }
    }

    private func mergeDefinitions(_ exchange: Exchange, choice:ICloudDefinitionChoice?) throws {
        var book = try organizationBook()
        func checkpoint(_ revision:UUID?) -> String? {
            guard let revision else { return nil }
            let ids = exchange.files.values.filter { $0.kind == .group }.map(\.name).sorted()
            return hash(Data((revision.uuidString + "|" + ids.joined()).utf8))
        }
        if choice == nil, let cached = exchange.ledger.definitionCheckpoint,
           checkpoint(book.revision) == cached { return }
        let groups = exchange.files.values.filter { $0.kind == .group }
        let events = Dictionary(grouping:groups,by:\.id)
        let anchors = exchange.ledger.definitionAnchors ?? [:]
        if book.revision == nil && !anchors.isEmpty {
            // Restoring the first arriving definition creates a new local file.
            // Keep the absent IDs protected across launches and partial downloads.
            exchange.ledger.awaitingDefinitions = Set(anchors.keys)
            try exchange.save()
        }
        let ids = Set(events.keys).union(book.entries.map(\.id)).union(anchors.keys)
        let before = exchange.report.pending + exchange.report.issues.count
        for id in ids.sorted(by:{ $0.uuidString < $1.uuidString }) {
            let allowRemoval = book.revision != nil && exchange.ledger.awaitingDefinitions?.contains(id) != true
            try exchange.attempt {
                try mergeDefinition(id,files:events[id] ?? [],exchange:exchange,book:&book,
                                    allowRemoval:allowRemoval,decision:choice)
            }
        }
        let complete = exchange.report.definitions.isEmpty &&
            before == exchange.report.pending + exchange.report.issues.count
        let mark = complete ? checkpoint(book.revision) : nil
        if mark != exchange.ledger.definitionCheckpoint {
            exchange.ledger.definitionCheckpoint = mark
            try exchange.save()
        }
    }

    /// Local directories are used by the package tests. Only the consent-bound
    /// iCloud entry point below is exposed to the app.
    func exchangeFiles(in container:URL, scope:String, enabled:Bool, webImages:Bool,
                       decision:ICloudResolution? = nil, definitions:Bool = false,
                       definitionChoice:ICloudDefinitionChoice? = nil, system:Bool = false,
                       authorize:@escaping () throws -> Void = {}) throws -> ICloudReport {
        guard enabled else { return ICloudReport() }
        try Task.checkCancellation()
        try authorize()
        guard try lastRename()?.pending != true else {
            throw Problem("分类批量改名尚未完成。请先到分类中继续改名或恢复，再同步。")
        }
        var existing = try entries()
        let ledger = inbox.root.at(".ClipFlowSync").at(hash(Data(scope.utf8)))
        let exchange = try Exchange(container:container,local:ledger,system:system,authorize:authorize)
        if let pending = exchange.ledger.installing, !pending.isEmpty {
            for (id,name) in pending {
                if fm.fileExists(atPath:saved(id).path) {
                    guard let file = SyncFile(name), try BundleIO.check(saved(id)).id == id,
                          try Record("manifest.json",in:saved(id)).sha256 == file.digest else { throw damaged }
                    exchange.remember(id,file:file)
                } else {
                    exchange.ledger.installing?[id] = nil
                }
            }
            try exchange.save()
        }
        for clip in existing where !clip.isTrashed && !exchange.ledger.received.contains(clip.id) {
            try exchange.attempt { try exchange.send(clip,from:saved(clip.id),includeImages:webImages) }
        }
        let snapshots = Dictionary(grouping:exchange.files.values.filter { $0.kind == .base || $0.kind == .web },by:\.id)
        let notes = Dictionary(grouping:exchange.files.values.filter { $0.kind == .edit },by:\.id)
        var present = Set(existing.map(\.id))
        for (id,variants) in snapshots {
            let base = variants.filter { $0.kind == .base }, full = variants.filter { $0.kind == .web }
            if base.count > 1 || (webImages && full.count > 1) {
                exchange.report.issues.append("快照 \(id.uuidString) 出现不同内容，未覆盖任何版本。")
                continue
            }
            // Never recreate a locally deleted version from a previous transfer.
            guard !present.contains(id), exchange.ledger.sent[id] == nil,
                  !exchange.ledger.received.contains(id) else { continue }
            let partial = id.imageProjection
            if exchange.ledger.received.contains(partial) && !present.contains(partial) { continue }
            let candidate = webImages ? full.first ?? base.first : base.first
            guard let file = candidate else { continue }
            if file.kind == .base && present.contains(partial) { continue }
            try exchange.attempt {
                let clip = try receive(file,via:exchange,existing:existing)
                present.insert(clip.id)
                existing.append(clip)
            }
        }
        if exchange.report.imported > 0 { existing = try entries() }
        for (item,versions) in Dictionary(grouping:existing,by:\.item) {
            try exchange.attempt {
                try mergeEdits(versions,files:notes[item] ?? [],exchange:exchange,decision:decision)
            }
        }
        if definitions {
            try exchange.attempt { try mergeDefinitions(exchange,choice:definitionChoice) }
        }
        try exchange.countUnconfirmed(includeImages:webImages,definitions:definitions)
        return exchange.report
    }

    #if canImport(Security)
    public func iCloudConsent(container:String) throws -> String {
        guard container.hasPrefix("iCloud."), !container.contains("$"),
              let token = fm.ubiquityIdentityToken as? NSObject else { throw account }
        return try CloudGrant.issue(token,container:container).consent.uuidString
    }

    public func syncICloud(container:String, consent:String, webImages:Bool,
                           decision:ICloudResolution? = nil, definitions:Bool = false,
                           definitionChoice:ICloudDefinitionChoice? = nil) throws -> ICloudReport {
        guard !consent.isEmpty, let identity = fm.ubiquityIdentityToken as? NSObject else { throw account }
        let grant = try CloudGrant.validate(container:container,consent:consent,token:identity)
        guard let root = fm.url(forUbiquityContainerIdentifier:container) else { throw account }
        // This actor runs off the UI thread. Recheck identity at every provider
        // boundary so an account change cannot silently redirect the next write.
        return try exchangeFiles(in:root,scope:grant.scope.uuidString,enabled:true,webImages:webImages,
                                 decision:decision,definitions:definitions,definitionChoice:definitionChoice,system:true) {
            try Task.checkCancellation()
            guard identity.isEqual(fm.ubiquityIdentityToken) else { throw account }
        }
    }

    public func evictICloudWebCopies(container:String, consent:String) throws -> Int {
        guard !consent.isEmpty, let identity = fm.ubiquityIdentityToken as? NSObject else { throw account }
        _ = try CloudGrant.validate(container:container,consent:consent,token:identity)
        guard let root = fm.url(forUbiquityContainerIdentifier:container) else { throw account }
        let folder = root.at("ClipFlowSync-v1")
        guard fm.fileExists(atPath:folder.path) else { return 0 }
        guard try fm.attributesOfItem(atPath:folder.path)[.type] as? FileAttributeType == .typeDirectory else { throw damaged }
        let keys: Set<URLResourceKey> = [.ubiquitousItemIsUploadedKey,.ubiquitousItemDownloadingStatusKey,
                                         .ubiquitousItemHasUnresolvedConflictsKey,.isRegularFileKey,.isSymbolicLinkKey]
        var count = 0
        for file in try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:Array(keys)) {
            try Task.checkCancellation()
            guard identity.isEqual(fm.ubiquityIdentityToken) else { throw account }
            guard let entry = SyncFile(file.lastPathComponent), entry.kind == .web else { continue }
            let values = try file.resourceValues(forKeys:keys)
            guard values.isRegularFile == true, values.isSymbolicLink != true,
                  values.ubiquitousItemIsUploaded == true, values.ubiquitousItemDownloadingStatus == .current,
                  values.ubiquitousItemHasUnresolvedConflicts == false else { continue }
            // FileManager coordinates this internally. The local library and
            // the item stored in iCloud remain intact.
            try fm.evictUbiquitousItem(at:file)
            count += 1
        }
        return count
    }
    #endif
}
