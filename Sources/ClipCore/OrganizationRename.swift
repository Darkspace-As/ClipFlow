import Foundation
import Intake

/// Rewrites one folder or tag subtree. A preview contains only the fields to
/// change. Historical versions, articles, media and unrelated edits stay intact.
public struct RenamePlan: Codable, Equatable {
    public enum Kind: String, Codable, CaseIterable {
        case folder = "文件夹", tag = "标签"
    }
    fileprivate struct Move: Codable, Equatable {
        var item: UUID
        var from: String
        var to: String
    }
    public let kind: Kind
    public let from: String
    public let to: String
    public let archived: Int
    public var count: Int { moves.count }
    public var definitions: Int {
        zip(before.entries,after.entries).filter { $0 != $1 }.count
    }
    fileprivate let before: OrganizationBook
    fileprivate let after: OrganizationBook
    fileprivate let moves: [Move]

    fileprivate static func make(kind:Kind, from:String, to:String, book:OrganizationBook, rows:[Clip]) throws -> Self {
        guard from != to, !to.hasPrefix(from + "/"), !from.hasPrefix(to + "/"),
              kind != .folder || (from != "默认收藏" && to != "默认收藏") else {
            throw Problem("请选择不同且互不包含的路径，默认收藏不能改名。")
        }
        func validate(_ path:String) throws {
            try OrganizationEntry(.folder,name:path).validate()
            if kind == .tag && path.rangeOfCharacter(from:CharacterSet(charactersIn:",，").union(.whitespacesAndNewlines)) != nil {
                throw Problem("单个标签名称不能包含空白或逗号。")
            }
        }
        try validate(from)
        try validate(to)
        func change(_ value:String) throws -> String {
            if value == to || value.hasPrefix(to + "/") { throw Problem("目标路径已有内容，请换一个名称。") }
            guard value == from || value.hasPrefix(from + "/") else { return value }
            let result = to + String(value.dropFirst(from.count))
            try validate(result)
            return result
        }
        var moves: [Move] = []
        var archived = 0
        for clip in Clip.catalog(rows,archived:true) {
            let old: String, new: String
            switch kind {
            case .folder:
                old = clip.personal.collection
                new = try change(old)
            case .tag:
                old = clip.personal.tags
                let tags = clip.tagNames
                let next = try tags.map(change)
                guard tags != next else { continue }
                new = next.joined(separator:", ")
            }
            if new != old {
                moves.append(Move(item:clip.item,from:old,to:new))
                if clip.isArchived { archived += 1 }
            }
        }
        var after = book
        for index in after.entries.indices {
            var entry = after.entries[index]
            if entry.kind == .folder && kind == .folder { entry.name = try change(entry.name) }
            entry.conditions = try Set(entry.conditions.map { key -> Grouping in
                switch (kind,key) {
                case (.folder,.folder(let path)): return .folder(try change(path))
                case (.tag,.tag(let path)): return .tag(try change(path))
                default: return key
                }
            })
            after.entries[index] = entry
        }
        try after.validate()
        guard !moves.isEmpty || after != book else { throw Problem("没有可改名的收藏或分类定义。") }
        return Self(kind:kind,from:from,to:to,archived:archived,before:book,after:after,
                    moves:moves.sorted { $0.item.uuidString < $1.item.uuidString })
    }
}

public struct RenameRun: Codable, Identifiable {
    public enum Phase:String,Codable { case applying, applied, undoing, undone }
    public let id:UUID
    public let plan:RenamePlan
    public fileprivate(set) var phase:Phase
    public fileprivate(set) var changed = 0
    public fileprivate(set) var skipped = 0
    public fileprivate(set) var definitionsSkipped = false
    public var pending:Bool { phase == .applying || phase == .undoing }
    // Persist one edit timestamp before the first write. After interruption a
    // coincidentally matching manual destination is not proof that we moved it.
    fileprivate var editTime: Date? = Date()
    fileprivate var appliedIDs = Set<UUID>()
    fileprivate var definitionsApplied = false
}

extension Library {
    private var renameFile:URL { inbox.root.at("LastRename.json") }

    public func previewRename(_ kind:RenamePlan.Kind,from:String,to:String) throws -> RenamePlan {
        try RenamePlan.make(kind:kind,from:from,to:to,book:organizationBook(),rows:entries())
    }

    public func lastRename() throws -> RenameRun? {
        guard FileManager.default.fileExists(atPath:renameFile.path) else { return nil }
        return try renameFile.read(RenameRun.self)
    }

    @discardableResult public func applyRename(_ plan:RenamePlan) throws -> RenameRun {
        guard try lastRename()?.pending != true else { throw Problem("请先继续上一次未完成的改名。") }
        let current = try previewRename(plan.kind,from:plan.from,to:plan.to)
        guard current == plan else { throw Problem("预览后分类或收藏有变化，请重新预览。") }
        let run = RenameRun(id:UUID(),plan:plan,phase:.applying)
        try run.persist(to:renameFile)
        return try performRename(run)
    }

    @discardableResult public func resumeRename(_ id:UUID,undo:Bool = false) throws -> RenameRun {
        guard var run = try lastRename(),run.id == id else { throw Problem("改名记录已变化，请重新打开。") }
        if undo && run.phase == .applied {
            run.phase = .undoing
            run.editTime = Date()
            try run.persist(to:renameFile)
        }
        return run.pending ? try performRename(run) : run
    }

    private func performRename(_ input:RenameRun) throws -> RenameRun {
        var run = input
        let plan = run.plan, undo = run.phase == .undoing
        let eligible = Set(Clip.catalog(try entries(),archived:true).map(\.item))
        let key:WritableKeyPath<Personal,String> = plan.kind == .folder ? \.collection : \.tags
        // Always recheck the one affected field on replay. Never restore a
        // whole Personal value from the preview, even after a power loss.
        if run.editTime == nil {
            run.editTime = Date()
            try run.persist(to:renameFile)
        }
        run.changed = 0
        run.skipped = 0
        for move in plan.moves where !undo || input.appliedIDs.contains(move.item) {
            try Task.checkCancellation()
            guard eligible.contains(move.item) else { run.skipped += 1; continue }
            let old = undo ? move.to : move.from
            let new = undo ? move.from : move.to
            let result = try updatePersonal(move.item) { p in
                guard p.trashedAt == nil, p.hidden != true, p[keyPath:key] == old else { return }
                p[keyPath:key] = new
                p.editedAt = run.editTime
            }
            if result[keyPath:key] == new, result.editedAt == run.editTime {
                run.appliedIDs.insert(move.item)
                run.changed += 1
            } else { run.skipped += 1 }
        }
        try Task.checkCancellation()
        if plan.definitions > 0 && (!undo || input.definitionsApplied) {
            var current = try organizationBook()
            let old = undo ? plan.after.entries : plan.before.entries
            let new = undo ? plan.before.entries : plan.after.entries
            if current.entries == old {
                current.entries = new
                _ = try saveOrganization(current)
                run.definitionsApplied = true
            } else if current.entries == new {
                run.definitionsApplied = true
            } else { run.definitionsSkipped = true }
        }
        run.phase = undo ? .undone : .applied
        try run.persist(to:renameFile)
        return run
    }
}
