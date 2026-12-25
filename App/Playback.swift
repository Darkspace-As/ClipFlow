import Foundation
import AVFoundation
import Combine
import ClipCore
import Intake

/// One transport shared by all readers, attachments and the library. Loading,
/// switching, restoring and unlocking never request playback.
@MainActor final class PlaybackController: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    enum Phase { case empty, loading, ready, playing, finished, failed }

    @Published private(set) var queue: PlaybackQueue
    @Published private(set) var phase = Phase.empty
    @Published private(set) var title = ""
    @Published private(set) var issue: String?
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var passage = ""
    @Published private(set) var player: AVPlayer?
    @Published private(set) var spectrumFile: URL?
    private let speech = AVSpeechSynthesizer()
    private var narration: Narration?
    private var utterance: AVSpeechUtterance?
    private var speechStart = 0
    private var movieTask: Task<Void, Never>?
    private var session = UUID()
    private var observation: Any?
    private var subscriptions = Set<AnyCancellable>()
    @Published private var clips: [UUID: Clip] = [:]
    private weak var source: Store?
    private var catalog: AnyCancellable?
    private var library: Library?
    private var missing = false
    private var lastWrite = Date.distantPast
    private static let key = "playback.queue.v1"
    static let resumeKey = "reading.resumeVideo"
    static let voiceKey = "playback.voice"
    static let rateKey = "playback.speechRate"
    private static var remembers: Bool { UserDefaults.standard.object(forKey: resumeKey) as? Bool ?? true }
    var progress: Double { duration > 0 ? min(1, max(0, elapsed / duration)) : 0 }
    var isVideo: Bool { queue.current?.asset != nil }
    var playing: Bool { phase == .playing }
    var canPlay: Bool { phase == .playing || phase == .ready || phase == .finished }

    override init() {
        queue = PlaybackQueue.restored(UserDefaults.standard.data(forKey: Self.key), resume: Self.remembers)
        super.init()
        speech.delegate = self
    }

    func attach(_ store: Store) {
        guard source !== store else { return }
        source = store
        let library = store.library
        // The cold-start placeholder is not evidence that a saved video vanished.
        self.library = library
        if !store.loadingLibrary || !store.clips.isEmpty { sync(store.clips,library:library) }
        catalog = store.$clips.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] entries in self?.sync(entries, library: library) }
    }

    private func sync(_ entries: [Clip], library: Library) {
        self.library = library
        let old = queue.current.flatMap { clips[$0.snapshot] }
        clips = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let defaults = UserDefaults.standard
        if defaults.data(forKey: Self.key) == nil, Self.remembers,
           let last = defaults.string(forKey: "reading.lastVideo"), let id = UUID(uuidString: last),
           let clip = entries.first(where: { PlaybackKey($0.id, video: id).accepts($0) }) {
            queue.add(PlaybackKey(clip.id, video: id), select: true)
            queue.record(defaults.double(forKey: "reading.video." + last))
            persist()
        }
        guard let key = queue.current else { return }
        guard let clip = clips[key.snapshot], key.accepts(clip) else {
            if !missing {
                stop()
                missing = true
                title = "条目不可用"
                fail("收藏可能已隐藏、移入回收站或缺少本地内容。恢复后可重试。")
            }
            return
        }
        let wasMissing = missing
        if title != clip.displayTitle { title = clip.displayTitle }
        let changed = old.map { previous in
            if key.asset == nil { return previous.displayBody != clip.displayBody }
            return key.localVideo(in: previous) != key.localVideo(in: clip) ||
                key.spectrumFileSize(in: previous) != key.spectrumFileSize(in: clip)
        } ?? false
        if old == nil || changed || phase == .empty || wasMissing {
            stop()
            if changed && !wasMissing { queue.record(0); persist() }
            prepare()
        }
    }

    func label(_ key: PlaybackKey) -> String {
        guard let clip = clips[key.snapshot], key.accepts(clip) else { return "内容不可用" }
        return clip.displayTitle
    }

    @discardableResult func add(_ key: PlaybackKey, select: Bool) -> Bool {
        let activate = select || queue.current == nil
        if activate && queue.current == key && phase != .failed && phase != .empty { return false }
        if activate { stop() }
        let added = queue.add(key, select: activate)
        persist()
        if activate { prepare() }
        return added
    }

    func step(_ delta: Int) {
        if let key = queue.neighbor(delta) { add(key, select: true) }
    }

    func remove(_ key: PlaybackKey) {
        let selected = queue.current == key
        if selected { stop() }
        queue.remove(key)
        persist()
        if selected { prepare() }
    }

    func clear() {
        stop()
        queue = PlaybackQueue()
        persist()
    }

    func clearPositions() {
        stop()
        queue.forgetProgress()
        persist()
        prepare()
    }

    func toggle() {
        if playing { pause(); return }
        guard canPlay else { return }
        if phase == .finished { seek(0) }
        if let player {
            player.play()
            phase = .playing
        } else if narration != nil {
            phase = .playing
            if utterance != nil, speech.isPaused, speech.continueSpeaking() { return }
            cancelSpeech()
            speakNext()
        }
    }

    func pause() {
        if let player {
            player.pause()
            let actual = player.currentTime().seconds
            if actual.isFinite && actual >= 0 && phase == .playing { elapsed = min(actual, duration) }
        }
        guard playing else { return }
        phase = .ready
        if utterance != nil && !speech.pauseSpeaking(at: .immediate) { cancelSpeech() }
        persistProgress()
    }

    func seek(_ value: Double) {
        guard canPlay, value.isFinite else { return }
        pause()
        cancelSpeech()
        let proposed = max(0, min(duration, value))
        if let narration {
            elapsed = Double(narration.boundary(Int(proposed)))
            passage = narration.passage(from: Int(elapsed)) ?? ""
        } else if let player {
            elapsed = proposed
            player.seek(to: CMTime(seconds: elapsed, preferredTimescale: 600))
        }
        phase = elapsed >= duration ? .finished : .ready
        persistProgress()
    }

    func speechSettingsChanged() {
        guard narration != nil else { return }
        pause()
        cancelSpeech()
    }

    private func stop() {
        pause()
        session = UUID()
        movieTask?.cancel()
        movieTask = nil
        subscriptions.removeAll()
        if let observation { player?.removeTimeObserver(observation) }
        observation = nil
        player?.replaceCurrentItem(with: nil)
        player = nil
        spectrumFile = nil
        cancelSpeech()
        narration = nil
        elapsed = 0
        duration = 0
        passage = ""
        issue = nil
        title = ""
        phase = .empty
        missing = false
    }

    private func prepare() {
        guard let key = queue.current else { return }
        guard let library, let clip = clips[key.snapshot], key.accepts(clip) else {
            missing = true
            title = "条目不可用"
            fail("本机找不到可播放的内容。请恢复收藏或移除此播放记录。")
            return
        }
        title = clip.displayTitle
        if let path = key.localVideo(in: clip) {
            let root = library.saved(clip.id)
            let file = root.appending(path: path)
            phase = .loading
            let generation = session
            movieTask = Task {
                do {
                    let item = try await Self.movie(file, root: root)
                    try Task.checkCancellation()
                    guard generation == session else { return }
                    let video = AVPlayer(playerItem: AVPlayerItem(asset: item.asset))
                    video.allowsExternalPlayback = false
                    var initial = queue.offset(duration: item.duration)
                    if initial > 0 {
                        let target = CMTime(seconds: initial, preferredTimescale: 600)
                        let restored: Bool = await video.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
                        if !restored {
                            let position = video.currentTime().seconds
                            initial = position.isFinite ? min(item.duration, max(0, position)) : 0
                        }
                    }
                    try Task.checkCancellation()
                    guard generation == session else { return }
                    duration = item.duration
                    elapsed = initial
                    if let expected = key.spectrumFileSize(in: clip),
                       let info = try? file.resourceValues(forKeys: [.fileSizeKey]), info.fileSize == expected {
                        spectrumFile = item.asset.url
                    }
                    player = video
                    phase = .ready
                    observe(video, generation: generation)
                } catch {
                    if generation == session && !Task.isCancelled {
                        fail("本地视频缺失或格式不受支持。请检查附件，或分享原文件到其他应用。")
                    }
                }
            }
        } else {
            let text = Narration(markdown: clip.displayBody)
            guard text.length > 0 else { fail("正文没有可朗读的文字。"); return }
            narration = text
            duration = Double(text.length)
            elapsed = Double(text.boundary(Int(queue.offset(duration: duration))))
            passage = text.passage(from: Int(elapsed)) ?? ""
            phase = .ready
        }
    }

    static func movie(_ file: URL, root: URL) async throws -> (asset: AVURLAsset, duration: Double) {
        guard file.isFileURL, root.isFileURL else { throw Problem("只能打开本地视频。") }
        let folder = root.resolvingSymlinksInPath().appending(path: "assets")
        let actual = file.resolvingSymlinksInPath()
        let info = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        guard actual.deletingLastPathComponent().path == folder.path, info.isSymbolicLink != true,
              ["mov", "mp4", "m4v"].contains(file.pathExtension.lowercased()),
              info.isRegularFile == true
        else { throw Problem("找不到本地视频。") }
        // Reference movies must not follow embedded references to any other resource.
        let asset = AVURLAsset(url: actual, options: [
            AVURLAssetReferenceRestrictionsKey: NSNumber(value: AVAssetReferenceRestrictions.forbidAll.rawValue)
        ])
        let playable = try await asset.load(.isPlayable)
        let protected = try await asset.load(.hasProtectedContent)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard playable, !protected, !tracks.isEmpty else { throw Problem("视频不可播放。") }
        let seconds = try await asset.load(.duration).seconds
        guard seconds.isFinite && seconds > 0 else { throw Problem("无法取得视频时长。") }
        return (asset, seconds)
    }

    private func observe(_ video: AVPlayer, generation: UUID) {
        guard let item = video.currentItem else { return }
        observation = video.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 2), queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, self.session == generation, self.canPlay, time.seconds.isFinite else { return }
                self.elapsed = min(self.duration, max(0, time.seconds))
                self.persistProgress(throttled: true)
            }
        }
        video.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, self.session == generation, self.canPlay, status == self.player?.timeControlStatus else { return }
                if status != .paused { self.phase = .playing }
                else if self.playing { self.phase = .ready; self.persistProgress() }
            }.store(in: &subscriptions)
        item.publisher(for: \.status).receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, self.session == generation, status == .failed else { return }
                self.fail("视频播放中断，请检查文件后重试。")
            }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in
                guard let self, self.session == generation else { return }
                self.finish()
            }.store(in: &subscriptions)
    }

    private func speakNext() {
        guard let narration, playing else { return }
        speechStart = narration.boundary(Int(elapsed))
        guard let text = narration.passage(from: speechStart) else { finish(); return }
        let next = AVSpeechUtterance(string: text)
        let defaults = UserDefaults.standard
        if let id = defaults.string(forKey: Self.voiceKey), !id.isEmpty {
            guard let voice = AVSpeechSynthesisVoice(identifier: id), !voice.voiceTraits.contains(.isPersonalVoice) else {
                fail("所选声线已不可用，请在播放设置中选择其他声线。")
                return
            }
            next.voice = voice
        }
        let rate = defaults.float(forKey: Self.rateKey)
        next.rate = rate > 0 ? min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, rate))
                            : AVSpeechUtteranceDefaultSpeechRate
        passage = text
        utterance = next
        speech.speak(next)
    }

    private func cancelSpeech() {
        let pending = utterance != nil
        utterance = nil
        if pending || speech.isSpeaking || speech.isPaused { speech.stopSpeaking(at: .immediate) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange,
                                       utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, self.playing, let active = self.utterance,
                  ObjectIdentifier(active) == id, range.location < active.speechString.utf16.count else { return }
            self.elapsed = Double(self.speechStart + range.location)
            self.persistProgress(throttled: true)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, let active = self.utterance, ObjectIdentifier(active) == id else { return }
            self.utterance = nil
            self.elapsed = Double(self.speechStart + active.speechString.utf16.count)
            if self.elapsed >= self.duration { self.finish() }
            else if self.playing { self.speakNext() }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, let active = self.utterance, ObjectIdentifier(active) == id else { return }
            self.utterance = nil
            self.phase = .ready
            self.persistProgress()
        }
    }

    private func finish() {
        elapsed = duration
        phase = .finished
        persistProgress()
    }

    private func fail(_ reason: String) {
        pause()
        phase = .failed
        issue = reason
    }

    private func persistProgress(throttled: Bool = false) {
        guard Self.remembers, !throttled || Date().timeIntervalSince(lastWrite) > 4 else { return }
        queue.record(elapsed)
        persist()
    }

    private func persist() {
        if let data = try? queue.serialized(resume: Self.remembers) {
            UserDefaults.standard.set(data, forKey: Self.key)
            lastWrite = Date()
        }
    }
}
