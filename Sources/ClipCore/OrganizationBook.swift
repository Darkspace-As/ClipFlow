import Foundation
import Intake

/// These definitions are independent of each item's actual folder and tags.
/// Deleting a definition cannot remove a clip or change a Personal sidecar.
public struct OrganizationEntry:Identifiable,Codable,Equatable {
    public enum Kind:String,CaseIterable,Codable {
        case folder = "固定文件夹", tagGroup = "标签组", smart = "智能筛选"
    }
    public var id:UUID
    public var name:String
    public var kind:Kind
    public var conditions:Set<Grouping>
    public var query:String
    public var any:Bool
    public var includeArchived:Bool
    public var order:ShelfSort
    public var hidden:Bool
    public init(_ kind:Kind,name:String = "",conditions:Set<Grouping> = [],query:String = "",
                any:Bool = false,includeArchived:Bool = false,order:ShelfSort = .recent) {
        self.id = UUID()
        self.kind = kind
        self.name = name
        self.conditions = conditions
        self.query = query
        self.any = any
        self.includeArchived = includeArchived
        self.order = order
        hidden = false
    }
    public var folder:Grouping? { kind == .folder ? .folder(name) : nil }
    public func items(in clips:[Clip]) -> [Clip] {
        Clip.catalog(clips,folder:folder,filters:Array(conditions),search:query,archived:includeArchived,order:order,anyFilter:any)
    }
    public func validate() throws {
        guard !name.isEmpty, name == name.trimmingCharacters(in:.whitespacesAndNewlines),
              name.count <= 120, query.count <= 1024, conditions.count <= 128,
              !name.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains)
        else { throw Problem("请检查名称、关键词或条件数量。名称最多 120 字。") }
        switch kind {
        case .folder:
            let path = name.components(separatedBy:"/")
            guard path.count <= 12, path.allSatisfy({ $0.blankNil != nil && ![".",".."].contains($0) }),
                  conditions.isEmpty, query.isEmpty else { throw Problem("请使用 / 分隔有效文件夹名，最多 12 层。") }
        case .tagGroup:
            guard !conditions.isEmpty, query.isEmpty,
                  conditions.allSatisfy({ if case .tag = $0 { return true }; return false })
            else { throw Problem("标签组至少要选择一个标签。") }
        case .smart:
            guard !conditions.isEmpty || query.blankNil != nil else { throw Problem("请填写关键词或选择筛选条件。") }
        }
        for condition in conditions {
            guard ![Grouping.trash,.hidden,.archived].contains(condition), condition.title.blankNil != nil,
                  condition.title.utf8.count <= 4096 else { throw Problem("不能保存此条件。回收站、隐藏和归档范围请单独管理。") }
        }
    }
}

public struct OrganizationBook:Codable,Equatable {
    public private(set) var revision:UUID?
    public var entries:[OrganizationEntry] = []
    public init() {}
    public mutating func put(_ entry:OrganizationEntry) throws {
        var next = self
        if let index = entries.firstIndex(where:{ $0.id == entry.id }) { next.entries[index] = entry }
        else { next.entries.append(entry) }
        try next.validate()
        self = next
    }
    public func validate() throws {
        guard entries.count <= 1000, Set(entries.map(\.id)).count == entries.count else {
            throw Problem("分类定义重复或已超过 1000 项。")
        }
        var names = Set<String>()
        for entry in entries {
            try entry.validate()
            guard names.insert(entry.kind.rawValue + "/" + entry.name.lowercased()).inserted else {
                throw Problem("同一分类中已有这个名称。")
            }
        }
    }
    fileprivate mutating func advance() { revision = UUID() }
}

extension Library {
    static let organizationFile = "Organization.json"
    public func organizationBook() throws -> OrganizationBook {
        try recoverPendingBackup()
        let url = inbox.root.at(Self.organizationFile)
        guard fm.fileExists(atPath:url.path) else { return OrganizationBook() }
        guard try url.bytes <= 4 << 20 else { throw Problem("分类定义过大。请从备份恢复。") }
        let value = try url.read(OrganizationBook.self)
        try value.validate()
        return value
    }
    @discardableResult public func saveOrganization(_ draft:OrganizationBook) throws -> OrganizationBook {
        let current = try organizationBook()
        guard draft.revision == current.revision else { throw Problem("分类已在其他窗口修改，请返回分类页重新打开。") }
        try draft.validate()
        if current == draft { return current }
        var next = draft
        next.advance()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys,.withoutEscapingSlashes]
        let data = try encoder.encode(next)
        guard data.count <= 4 << 20 else { throw Problem("分类定义已达 4 MiB，请减少筛选条件。") }
        try inbox.root.mkdir()
        try data.write(to:inbox.root.at(Self.organizationFile),options:.atomic)
        return next
    }
}
