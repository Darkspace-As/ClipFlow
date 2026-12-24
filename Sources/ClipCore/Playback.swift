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

    /// The intake path for a user-provided file has no remote source.
    /// Never opt an extracted web reference into audio analysis.
    public func spectrumFileSize(in clip: Clip) -> Int? {
        guard localVideo(in: clip) != nil, let asset,
              let entry = clip.assets.first(where: { $0.id == asset }),
              entry.source == nil, let size = entry.size, size > 0 else { return nil }
        return size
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

/// Spectrum of a short, measured PCM window. The amplitudes are peak
/// magnitudes in logarithmic bands, mapped from -72...0 dBFS to 0...1.
public struct PlaybackSpectrum: Sendable {
    public struct Frame: Sendable {
        public let start: Double
        public let levels: [Double]
        public func covers(_ time: Double) -> Bool {
            time >= start && time < start + PlaybackSpectrum.interval
        }
    }

    private static let count = 1024
    private static let interval = 0.125
    private static let limits: [Double] = [80, 125, 180, 250, 355, 500, 710, 1000,
                                            1400, 2000, 2800, 4000, 5600, 8000, 11200, 16000]
    private static let hann = (0..<count).map { 0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(count)) }
    private static let roots = (0..<(count / 2)).map { i -> (Double, Double) in
        let angle = -2 * Double.pi * Double(i) / Double(count)
        return (cos(angle), sin(angle))
    }
    public private(set) var frames: [Frame] = []
    private var samples: [Double] = []
    private var rate = 0.0
    private var start = 0.0
    private var next = 0.0

    public init() {}

    /// Preserve the presentation timeline across short decoder buffers.
    /// Deliberately use channel one so opposite-phase stereo cannot cancel.
    @discardableResult public mutating func append(_ pcm: [Float], channels: Int, rate: Double, time: Double) -> Bool {
        guard (1...8).contains(channels), (8000...192000).contains(rate), time.isFinite,
              !pcm.isEmpty, pcm.count % channels == 0 else { return false }
        if self.rate != rate || (!samples.isEmpty && abs(start + Double(samples.count) / rate - time) > 2 / rate) {
            self.rate = rate
            samples.removeAll(keepingCapacity: true)
            next = time
        }
        let available = pcm.count / channels
        var cursor = 0
        while cursor < available {
            if samples.isEmpty {
                let advance = (next - time) * rate
                if advance >= Double(available) { break }
                if advance > 0 { cursor = max(cursor, Int(advance.rounded())) }
                guard cursor < available else { break }
                start = time + Double(cursor) / rate
            }
            let end = min(available, cursor + Self.count - samples.count)
            for i in cursor..<end {
                let sample = pcm[i * channels]
                guard sample.isFinite else { return false }
                samples.append(Double(sample))
            }
            cursor = end
            if samples.count == Self.count {
                frames.append(Frame(start: start, levels: Self.analyze(samples, rate: rate)))
                next = start + Self.interval
                samples.removeAll(keepingCapacity: true)
            }
        }
        return true
    }

    private static func analyze(_ x: [Double], rate: Double) -> [Double] {
        let mean = x.reduce(0, +) / Double(count)
        var real = [Double](repeating: 0, count: count)
        var imag = real
        var j = 0
        for i in 0..<count {
            real[j] = (x[i] - mean) * hann[i]
            var bit = count / 2
            while bit > 0 && j & bit != 0 { j ^= bit; bit >>= 1 }
            j ^= bit
        }
        var size = 2
        while size <= count {
            let half = size / 2
            for base in stride(from: 0, to: count, by: size) {
                for k in 0..<half {
                    let a = base + k, b = a + half
                    let (c, s) = roots[k * (count / size)]
                    let r = real[b] * c - imag[b] * s
                    let im = real[b] * s + imag[b] * c
                    real[b] = real[a] - r
                    imag[b] = imag[a] - im
                    real[a] += r
                    imag[a] += im
                }
            }
            size *= 2
        }
        var peaks = [Double](repeating: 0, count: limits.count)
        var band = 0
        for bin in 1..<(count / 2) {
            let frequency = Double(bin) * rate / Double(count)
            while band < limits.count && frequency > limits[band] { band += 1 }
            if band == limits.count { break }
            peaks[band] = max(peaks[band], real[bin] * real[bin] + imag[bin] * imag[bin])
        }
        let scale = 4.0 / Double(count)
        return peaks.map { power in
            guard power > 0 else { return 0 }
            return max(0, min(1, 1 + 10 * log10(power * scale * scale) / 72))
        }
    }
}
