import SwiftUI
import AVKit
import AVFoundation
import Combine
import ClipCore

struct PlaybackHost: ViewModifier {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var playback: PlaybackController
    @EnvironmentObject private var context: ContextState
    @Environment(\.scenePhase) private var phase
    private var concealed: Bool { context.mode == .privacy && !context.reveal }

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if store.selection == nil && !concealed { PlaybackBar() }
            }
            .task { playback.attach(store) }
            .onChange(of: phase) { _, phase in if phase != .active { playback.pause() } }
            .onChange(of: concealed) { _, hidden in if hidden { playback.pause() } }
            .onDisappear { if phase != .active { playback.pause() } }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
                .receive(on: DispatchQueue.main)) { _ in
                playback.pause()
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
                .receive(on: DispatchQueue.main)) { event in
                if let reason = event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                   reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                    playback.pause()
                }
            }
    }
}

struct PlaybackBar: View {
    @EnvironmentObject private var context: ContextState
    @EnvironmentObject private var playback: PlaybackController
    @AppStorage("playback.showBar") private var showBar = true
    @AppStorage("playback.hue") private var hue = 0.48
    @State private var opened = false
    var body: some View {
        if showBar && playback.phase != .empty && (context.mode != .privacy || context.reveal) {
            HStack(spacing: 6) {
                Button { opened = true } label: {
                    HStack {
                        ZStack {
                            Circle().stroke(.secondary.opacity(0.16), lineWidth: 3)
                            Circle().trim(from: 0, to: CGFloat(playback.progress))
                                .stroke(Color(hue: hue, saturation: 0.7, brightness: 0.68), lineWidth: 3)
                                .rotationEffect(.degrees(-90))
                            Image(systemName: playback.isVideo ? "film" : "text.quote")
                        }.frame(width: 32, height: 32)
                        Text(verbatim: playback.title).font(.subheadline).foregroundStyle(.primary)
                            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }.contentShape(Rectangle())
                }
                .accessibilityLabel("打开播放器 · " + playback.title)
                .accessibilityValue(playback.progress.formatted(.percent.precision(.fractionLength(0))))
                if playback.phase == .loading { ProgressView() }
                if playback.canPlay {
                    Button(playback.playing ? "暂停" : "播放", systemImage: playback.playing ? "pause.fill" : "play.fill") {
                        if playback.isVideo && !playback.playing { opened = true }
                        playback.toggle()
                    }.labelStyle(.iconOnly).frame(minWidth: 40, minHeight: 44)
                }
                Button("隐藏播放条", systemImage: "xmark") {
                    playback.pause()
                    showBar = false
                }.labelStyle(.iconOnly).frame(minWidth: 36, minHeight: 44)
            }
            .padding(.horizontal, 13).padding(.vertical, 2).flowGlass()
            .frame(maxWidth: 490).padding(.horizontal).padding(.vertical, 5)
            .sheet(isPresented: $opened) { PlaybackSheet().modifier(ContextShield()) }
        }
    }
}

private struct PlaybackSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            PlaybackCenter()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
                }
        }
    }
}

struct ReaderPlaybackActions: View {
    let clip: Clip
    let open: () -> Void
    @EnvironmentObject private var playback: PlaybackController
    @EnvironmentObject private var store: Store
    var body: some View {
        let article = PlaybackKey(clip.id)
        if article.accepts(clip) {
            Button("朗读正文", systemImage: "speaker.wave.2") {
                playback.add(article, select: true)
                if !playback.playing { playback.toggle() }
                open()
            }
            Button("正文加入播放队列", systemImage: "text.badge.plus") {
                store.notice = playback.add(article, select: false) ? "已加入播放队列" : "正文已在播放队列中"
            }
        }
        Button("播放器与队列", systemImage: "play.circle", action: open)
    }
}

struct PlaybackMovieButton: View {
    let clip: Clip
    let id: UUID
    let url: URL
    @EnvironmentObject private var playback: PlaybackController
    @State private var opened = false
    @State private var notice: String?
    var body: some View {
        let key = PlaybackKey(clip.id, video: id)
        VStack(alignment: .leading, spacing: 10) {
            Button("打开本地视频", systemImage: "play.rectangle.fill") {
                playback.add(key, select: true)
                opened = true
            }
            .disabled(!key.accepts(clip))
            Button("加入播放队列", systemImage: "text.badge.plus") {
                notice = playback.add(key, select: false) ? "视频已加入播放队列。" : "视频已在队列中。"
            }
            .disabled(!key.accepts(clip))
            if let notice { Text(notice).font(.caption).foregroundStyle(.secondary) }
            ShareLink(item: url) { Label("分享视频文件", systemImage: "square.and.arrow.up") }
        }
        .buttonStyle(.borderless)
        .sheet(isPresented: $opened) { PlaybackSheet().modifier(ContextShield()) }
    }
}

/// Unsaved intake files may be replaced on retry. Their temporary paths never
/// enter the saved playback queue or the progress store.
struct DraftMovieButton: View {
    let file: URL
    let root: URL
    @EnvironmentObject private var playback: PlaybackController
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var context: ContextState
    @State private var opened = false
    @State private var video: AVPlayer?
    @State private var errorText: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button("预览本机视频", systemImage: "play.rectangle") {
                playback.pause()
                opened = true
            }
            ShareLink(item: file) { Label("分享视频文件", systemImage: "square.and.arrow.up") }
        }
        .buttonStyle(.borderless)
        .sheet(isPresented: $opened) {
            NavigationStack {
                Group {
                    if let video { VideoPlayer(player: video) }
                    else if let errorText { Text(errorText).padding() }
                    else { ProgressView("检查本地文件") }
                }
                .navigationTitle("视频预览")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("关闭") { opened = false } }
                .task {
                    errorText = nil
                    do {
                        let item = try await PlaybackController.movie(file, root: root)
                        try Task.checkCancellation()
                        let movie = AVPlayer(playerItem: AVPlayerItem(asset: item.asset))
                        movie.allowsExternalPlayback = false
                        video = movie
                    } catch {
                        if !Task.isCancelled { errorText = "无法播放，请检查视频格式或分享原文件。" }
                    }
                }
                .onChange(of: phase) { _, state in if state != .active { video?.pause() } }
                .onChange(of: context.mode == .privacy && !context.reveal) { _, hidden in if hidden { video?.pause() } }
                .onDisappear { video?.pause(); video = nil }
            }.modifier(ContextShield())
        }
    }
}

struct PlaybackCenter: View {
    @EnvironmentObject private var playback: PlaybackController
    @EnvironmentObject private var context: ContextState
    @State private var clear = false
    @State private var proposed: Double?
    @AppStorage("playback.hue") private var hue = 0.48
    @AppStorage("playback.showBar") private var showBar = true
    private var accent: Color { Color(hue: hue, saturation: 0.8, brightness: 0.64) }
    var body: some View {
        Group {
            if context.mode == .privacy && !context.reveal {
                ContentUnavailableView("播放器已遮挡", systemImage: "eye.slash")
            } else {
                List {
                    if let current = playback.queue.current {
                        nowPlaying(current)
                    } else {
                        ContentUnavailableView("尚未选择播放内容", systemImage: "play.circle",
                            description: Text("从阅读页选择「朗读正文」，或打开已保存的视频。"))
                    }
                    Section("播放队列 · \(playback.queue.entries.count)") {
                        ForEach(playback.queue.entries) { key in
                            Button { playback.add(key, select: true) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: key.asset == nil ? "text.quote" : "film")
                                    Text(verbatim: playback.label(key)).foregroundStyle(.primary).lineLimit(2)
                                    Spacer()
                                    if playback.queue.current == key { Image(systemName: "checkmark") }
                                }
                            }.swipeActions {
                                Button("移出队列", role: .destructive) { playback.remove(key) }
                            }
                        }
                        if !playback.queue.entries.isEmpty {
                            Button("清空播放队列", role: .destructive) { clear = true }
                                .confirmationDialog("清空播放队列及进度？收藏、附件和笔记均会保留。", isPresented: $clear, titleVisibility: .visible) {
                                    Button("清空队列", role: .destructive) { playback.clear() }
                                }
                        }
                    }
                    Section {
                        Toggle("显示悬浮播放条", isOn: $showBar)
                        NavigationLink("声线、速度与播放设置") { PlaybackSettings() }
                    } footer: {
                        Text("切换条目后请手动点播放。进入后台、断开耳机或发生中断时暂停。")
                    }
                }
            }
        }
        .navigationTitle("播放器")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: playback.queue.current) { _, _ in proposed = nil }
        .onDisappear { if playback.isVideo { playback.pause() } }
    }

    @ViewBuilder private func nowPlaying(_ current: PlaybackKey) -> some View {
        Section {
            Text(verbatim: playback.title).font(.headline)
            if playback.phase == .loading { ProgressView("载入本地视频") }
            if let error = playback.issue {
                Text(error).font(.callout).foregroundStyle(.orange)
                Button("重试", systemImage: "arrow.clockwise") { playback.add(current, select: true) }
            }
            if let video = playback.player, playback.phase != .failed {
                VideoPlayer(player: video).aspectRatio(16.0 / 9.0, contentMode: .fit)
                MovieSpectrumView(player: video, file: playback.spectrumFile, playing: playback.playing)
                    .id(ObjectIdentifier(video))
            } else if !playback.passage.isEmpty {
                Text(verbatim: playback.passage).lineLimit(6).foregroundStyle(.secondary)
            }
            if playback.canPlay {
                VStack(spacing: 8) {
                    Slider(value: Binding(get: { proposed ?? playback.elapsed }, set: { proposed = $0 }),
                           in: 0...max(1, playback.duration), onEditingChanged: { editing in
                        if editing { playback.pause() }
                        else if let value = proposed { playback.seek(value); proposed = nil }
                    }).tint(accent).accessibilityLabel("播放进度")
                        .accessibilityAdjustableAction { direction in
                            let amount = playback.isVideo ? 10.0 : 60.0
                            switch direction {
                            case .increment: playback.seek(playback.elapsed + amount)
                            case .decrement: playback.seek(playback.elapsed - amount)
                            @unknown default: break
                            }
                        }
                    HStack {
                        if playback.isVideo {
                            Text(clock(proposed ?? playback.elapsed) + " / " + clock(playback.duration))
                        } else {
                            Text(playback.progress.formatted(.percent.precision(.fractionLength(0))))
                        }
                        Spacer()
                        Text(playback.phase == .finished ? "已播放完毕" : playback.playing ? "正在播放" : "等待播放")
                    }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    HStack(spacing: 32) {
                        Button("上一条", systemImage: "backward.end.fill") { playback.step(-1) }
                            .disabled(playback.queue.neighbor(-1) == nil)
                        Button(playback.playing ? "暂停" : playback.phase == .finished ? "重播" : "播放",
                               systemImage: playback.playing ? "pause.circle.fill" : "play.circle.fill") {
                            playback.toggle()
                        }.font(.largeTitle)
                        Button("下一条", systemImage: "forward.end.fill") { playback.step(1) }
                            .disabled(playback.queue.neighbor(1) == nil)
                    }
                    .buttonStyle(.borderless).labelStyle(.iconOnly).tint(accent).frame(minHeight: 48)
                }
            }
        }
    }

    private func clock(_ seconds: Double) -> String {
        let value = Int(min(1_000_000_000, max(0, seconds)))
        return String(format: "%02d:%02d", value / 60, value % 60)
    }
}

struct PlaybackSettings: View {
    @EnvironmentObject private var playback: PlaybackController
    @AppStorage("reading.resumeVideo") private var resume = true
    @AppStorage("playback.spectrum") private var spectrum = false
    @AppStorage("playback.showBar") private var showBar = true
    @AppStorage("playback.voice") private var voice = ""
    @AppStorage("playback.speechRate") private var rate = Double(AVSpeechUtteranceDefaultSpeechRate)
    @AppStorage("playback.hue") private var hue = 0.48
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var confirm = false
    var body: some View {
        Form {
            Section {
                Picker("系统声线", selection: $voice) {
                    Text("系统默认").tag("")
                    if !voice.isEmpty && !voices.contains(where: { $0.identifier == voice }) {
                        Text("已选声线暂不可用").tag(voice)
                    }
                    ForEach(voices, id: \.identifier) { option in
                        Text(option.name + " · " + option.language).tag(option.identifier)
                    }
                }
                LabeledContent("朗读速度", value: rate.formatted(.number.precision(.fractionLength(2))))
                Slider(value: $rate, in: 0.15...0.85, step: 0.05) { Text("朗读速度") }
                Button("恢复系统语速") { rate = Double(AVSpeechUtteranceDefaultSpeechRate) }
            } header: { Text("朗读") } footer: {
                Text("使用系统提供的声线。更换声线或语速时会暂停，点播放后从当前位置继续。")
            }
            Section {
                Toggle("显示悬浮播放条", isOn: $showBar)
                Toggle("恢复上次条目和进度", isOn: $resume)
                Toggle("本地视频频谱", isOn: $spectrum)
                Slider(value: $hue, in: 0...1) { Text("进度环与频谱色相") }
                    .tint(Color(hue: hue, saturation: 0.8, brightness: 0.64))
                Button("清除播放进度", role: .destructive) { confirm = true }
                    .confirmationDialog("从头播放所有条目？播放队列会保留。", isPresented: $confirm, titleVisibility: .visible) {
                        Button("清除进度", role: .destructive) { playback.clearPositions() }
                    }
            } footer: {
                Text("只记录本机收藏编号和进度。恢复后不会自动播放。关闭恢复将清除进度，保留队列。视频频谱只在播放器可见时分析已导入视频的首声道，不录音、不另存音轨。")
            }
        }
        .navigationTitle("播放设置")
        .task {
            voices = AVSpeechSynthesisVoice.speechVoices()
                .filter { !$0.voiceTraits.contains(.isPersonalVoice) }
                .sorted { ($0.language, $0.name) < ($1.language, $1.name) }
        }
        .onChange(of: voice) { _, _ in playback.speechSettingsChanged() }
        .onChange(of: rate) { _, _ in playback.speechSettingsChanged() }
        .onChange(of: resume) { _, enabled in if !enabled { playback.clearPositions() } }
    }
}
