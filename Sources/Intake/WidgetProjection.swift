import Foundation

public enum ClipWidgetKind: String, CaseIterable {
    case quote, frame, footprint, daily, latest, covers, random
    public var identifier: String { "ClipFlow." + rawValue }
    public var name: String {
        switch self {
        case .quote: return "一句话"
        case .frame: return "图片相框"
        case .footprint: return "收藏足迹"
        case .daily: return "每日回顾"
        case .latest: return "最近收藏"
        case .covers: return "封面流"
        case .random: return "随机翻阅"
        }
    }
}

/// App preferences stay in the containing app. The widget gets neither a folder name
/// nor the list of user selections, only cards authorized for this projection.
public struct ClipWidgetOptions: Codable, Equatable {
    public enum Range: String, Codable, CaseIterable {
        case all = "全部可见收藏", starred = "星标", folder = "指定文件夹", picked = "手动选择"
    }
    public enum Paper: String, Codable, CaseIterable {
        case neutral = "跟随系统", warm = "暖纸", green = "柔绿", blue = "雾蓝"
    }
    public enum Interval: Int, Codable, CaseIterable {
        case halfHour = 30, hour = 60, sixHours = 360, day = 1440
        public var label: String { self == .halfHour ? "30 分钟" : "\(rawValue / 60) 小时" }
    }

    public var enabled = false
    public var range: Range = .starred
    public var folder = ""
    public var picked: Set<UUID> = []
    public var includeArchived = false
    public var excerpts = false
    public var images = false
    public var openItem = false
    public var paper: Paper = .neutral
    public var interval: Interval = .hour
    public init() {}
}

/// In-memory candidate only. No archive paths, raw source, URL or note fields.
public struct WidgetCandidate: Equatable {
    let id: UUID
    let title: String
    let first, last: Date
    let highlighted, folder: String
    let starred, archived, hidden, trashed: Bool

    public init(id: UUID, title: String, first: Date, last: Date, highlighted: String, folder: String,
                starred: Bool, archived: Bool, hidden: Bool, trashed: Bool) {
        self.id = id
        self.title = title
        self.first = first
        self.last = last
        self.highlighted = highlighted
        self.folder = folder
        self.starred = starred
        self.archived = archived
        self.hidden = hidden
        self.trashed = trashed
    }

    public func included(by settings: ClipWidgetOptions) -> Bool {
        guard !hidden, !trashed, !archived || settings.includeArchived else { return false }
        switch settings.range {
        case .all: return true
        case .starred: return starred
        case .folder: return !folder.isEmpty && settings.folder == folder
        case .picked: return settings.picked.contains(id)
        }
    }
}

public struct WidgetProjection: Codable {
    public struct Card: Codable, Identifiable {
        public let id: UUID
        public let title: String
        public let first: Date
        public let quote: String?
        public let thumbnail: Data?
    }

    public static let maxCards = 50
    public static let maxThumbnails = 10
    public static let imageLimit = 128 * 1024
    public let updated: Date
    public let cards: [Card]
    public let paper: ClipWidgetOptions.Paper
    public let interval: ClipWidgetOptions.Interval
    public let openItem: Bool
    private let version: Int

    public init?(options: ClipWidgetOptions, candidates: [WidgetCandidate], locked: Bool, schemeEnabled: Bool,
                 now: Date = Date(), thumbnail: (UUID) throws -> Data? = { _ in nil }) rethrows {
        guard options.enabled && !locked else { return nil }
        version = 1
        paper = options.paper
        interval = options.interval
        openItem = options.openItem && schemeEnabled
        updated = now
        var known = Set<UUID>()
        var list: [Card] = []
        var images = 0
        let sorted = candidates.filter { $0.included(by: options) }.sorted {
            $0.last == $1.last ? $0.id.uuidString < $1.id.uuidString : $0.last > $1.last
        }
        for c in sorted where known.insert(c.id).inserted {
            var jpeg: Data?
            if options.images, images < Self.maxThumbnails, let data = try thumbnail(c.id),
               !data.isEmpty, data.count <= Self.imageLimit {
                images += 1
                jpeg = data
            }
            var excerpt: String?
            if options.excerpts {
                let line = c.highlighted.split(maxSplits: 1, whereSeparator: \.isNewline).first
                if let line { excerpt = String(line.prefix(140)) }
            }
            list.append(Card(id: c.id, title: String(c.title.prefix(72)), first: c.first,
                             quote: excerpt, thumbnail: jpeg))
            if list.count == Self.maxCards { break }
        }
        cards = list
    }

    public func link(for card: Card) -> URL? {
        guard openItem, cards.contains(where: { $0.id == card.id }) else { return nil }
        return URL(string: "clipflow://open?id=" + card.id.uuidString)
    }

    public func display(_ kind: ClipWidgetKind, at date: Date, calendar: Calendar = .current) -> [Card] {
        let candidates: [Card]
        switch kind {
        case .quote: candidates = cards.filter { $0.quote != nil }
        case .covers, .frame: candidates = cards.filter { $0.thumbnail != nil }
        case .random: return cards.randomElement().map { [$0] } ?? []
        case .latest: return Array(cards.prefix(3))
        case .footprint: return Array(cards.prefix(1))
        case .daily: candidates = cards
        }
        guard !candidates.isEmpty else { return [] }
        let instant = kind == .daily ? calendar.startOfDay(for: date) : date
        let period = kind == .daily ? 86_400 : interval.rawValue * 60
        let index = Int(instant.timeIntervalSince1970) / period
        let offset = (index % candidates.count + candidates.count) % candidates.count
        let count = kind == .covers ? min(3, candidates.count) : 1
        return (0..<count).map { candidates[(offset + $0) % candidates.count] }
    }

    public func footprint(ending date: Date, calendar: Calendar = .current) -> [Int] {
        let today = calendar.startOfDay(for: date)
        var counts = Array(repeating: 0, count: 28)
        for card in cards {
            if let age = calendar.dateComponents([.day], from: calendar.startOfDay(for: card.first), to: today).day,
               counts.indices.contains(age) { counts[27 - age] += 1 }
        }
        return counts
    }

    public func nextRequest(_ kind: ClipWidgetKind, after date: Date, calendar: Calendar = .current) -> Date {
        let preferred = date.addingTimeInterval(TimeInterval(interval.rawValue * 60))
        guard kind == .daily || kind == .footprint else { return preferred }
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? preferred
    }

    fileprivate var valid: Bool {
        version == 1 && cards.count <= Self.maxCards && Set(cards.map(\.id)).count == cards.count &&
        cards.compactMap(\.thumbnail).count <= Self.maxThumbnails &&
        cards.allSatisfy { $0.title.count <= 72 && ($0.quote?.count ?? 0) <= 140 &&
            ($0.thumbnail?.count ?? 0) <= Self.imageLimit }
    }
}

/// The only file the WidgetKit extension reads. Removal cannot descend into Library or Inbox.
public struct WidgetProjectionStore {
    private let file: URL
    private static let fileLimit = 2 * 1024 * 1024
    public init(_ inbox: Inbox) {
        file = inbox.root.appendingPathComponent("WidgetProjection.plist", isDirectory: false)
    }

    public func read() throws -> WidgetProjection? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size <= Self.fileLimit else { throw Problem("小组件数据异常，请更新内容。") }
        let projection = try PropertyListDecoder().decode(WidgetProjection.self, from: Data(contentsOf: file))
        guard projection.valid else { throw Problem("小组件数据已过期，请更新内容。") }
        return projection
    }

    public func publish(_ projection: WidgetProjection?) throws {
        guard let projection else { return try clear() }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(projection)
        guard projection.valid && data.count <= Self.fileLimit else { throw Problem("请缩小小组件内容范围。") }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: file, options: [.atomic])
        #endif
    }

    public func clear() throws {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw Problem("小组件路径不是普通文件，未移除其他资料。")
        }
        try FileManager.default.removeItem(at: file)
    }
}
