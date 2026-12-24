import Foundation

/// The only media identifiers persisted in the player. No URL, content,
/// user-written text, access token or instruction to autoplay is serialized.
public struct PlaybackKey: Identifiable, Codable, Hashable, Sendable {
    public let snapshot: UUID
    public let asset: UUID?
    public var id: Self { self }

    public init(_ snapshot: UUID, video: UUID? = nil) {
        self.snapshot = snapshot
        self.asset = video
    }

    public func accepts(_ clip: Clip) -> Bool {
        guard clip.id == snapshot, !clip.isTrashed, clip.personal.hidden != true else { return false }
        if asset != nil { return localVideo(in: clip) != nil }
        return !clip.displayBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func localVideo(in clip: Clip) -> String? {
        guard clip.id == snapshot, !clip.isTrashed, clip.personal.hidden != true, let asset,
              let entry = clip.assets.first(where: { $0.id == asset }),
              entry.role == .video, entry.result == .saved, let path = entry.path,
              path.wholeMatch(of: #/assets/[0-9]{1,4}\.(mov|mp4|m4v)/#) != nil else { return nil }
        return path
    }
}

public struct PlaybackQueue: Codable, Equatable, Sendable {
    public private(set) var entries: [PlaybackKey] = []
    public private(set) var current: PlaybackKey?
    private var positions: [PlaybackKey: Double] = [:]

    public init() {}

    public static func restored(_ data: Data?, resume: Bool) -> PlaybackQueue {
        guard let data, let saved = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        var queue = Self()
        var seen = Set<PlaybackKey>()
        queue.entries = saved.entries.filter { seen.insert($0).inserted }
        if resume {
            if let current = saved.current, seen.contains(current) { queue.current = current }
            queue.positions = saved.positions.filter { seen.contains($0.key) && $0.value.isFinite && $0.value >= 0 }
        }
        return queue
    }

    public func serialized(resume: Bool) throws -> Data {
        var snapshot = self
        if !resume {
            snapshot.current = nil
            snapshot.forgetProgress()
        }
        return try JSONEncoder().encode(snapshot)
    }

    @discardableResult public mutating func add(_ key: PlaybackKey, select: Bool) -> Bool {
        let fresh = !entries.contains(key)
        if fresh { entries.append(key) }
        if select { current = key }
        return fresh
    }

    public func neighbor(_ delta: Int) -> PlaybackKey? {
        guard let current, let index = entries.firstIndex(of: current), delta == -1 || delta == 1,
              entries.indices.contains(index + delta) else { return nil }
        return entries[index + delta]
    }

    public mutating func remove(_ key: PlaybackKey) {
        if current == key { current = neighbor(1) ?? neighbor(-1) }
        entries.removeAll { $0 == key }
        positions[key] = nil
    }

    public mutating func record(_ measured: Double) {
        guard let current, measured.isFinite, measured >= 0 else { return }
        positions[current] = measured
    }

    public func offset(duration: Double) -> Double {
        guard let current, duration.isFinite, duration > 0, let measured = positions[current],
              measured.isFinite, measured >= 0, measured < duration else { return 0 }
        return measured
    }

    public mutating func forgetProgress() { positions.removeAll() }
}

/// Speech callbacks report UTF-16 ranges. Keep text in memory only. Chunk at
/// grapheme boundaries and round seeks down so resuming never splits an emoji.
public struct Narration {
    private let text: NSString
    public var length: Int { text.length }

    public init(markdown: String) {
        let parts = ReadingDocument(markdown).blocks
            .filter { $0.imagePath == nil }
            .map { $0.plain(links: false) }
        text = parts.joined(separator: "\n\n") as NSString
    }

    public func boundary(_ n: Int) -> Int {
        if n <= 0 { return 0 }
        if n >= length { return length }
        return text.rangeOfComposedCharacterSequence(at: n).location
    }

    public func passage(from position: Int) -> String? {
        let start = boundary(position)
        guard start < length else { return nil }
        var end = boundary(min(length, start + 480))
        if end == start { end = NSMaxRange(text.rangeOfComposedCharacterSequence(at: start)) }
        if end < length, end - start > 120 {
            let range = NSRange(location: start + 120, length: end - start - 120)
            let mark = text.rangeOfCharacter(from: CharacterSet(charactersIn: "。！？；.!?;\n"),
                                             options: .backwards, range: range)
            if mark.location != NSNotFound {
                let split = boundary(NSMaxRange(mark))
                if split > start { end = split }
            }
        }
        return text.substring(with: NSRange(location: start, length: end - start))
    }
}
