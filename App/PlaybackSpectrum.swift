import SwiftUI
import AVFoundation
import AudioToolbox
import CoreMedia
import Combine
import ClipCore
import Intake

/// Only reachable from the saved-video player. A short read-ahead on a
/// separate actor keeps decoding and FFT work off the main actor. The slice
/// contains magnitudes and timestamps only and is released on cancellation.
private actor SpectrumDecoder {
    private let asset: AVURLAsset
    private var track: AVAssetTrack?

    init(file: URL) {
        asset = AVURLAsset(url: file, options: [
            AVURLAssetReferenceRestrictionsKey: NSNumber(value: AVAssetReferenceRestrictions.forbidAll.rawValue)
        ])
    }

    func slice(from start: Double) async throws -> [PlaybackSpectrum.Frame] {
        try Task.checkCancellation()
        if track == nil {
            let protected = try await asset.load(.hasProtectedContent)
            guard !protected else { throw Problem("受保护内容不可分析。") }
            let audio = try await asset.loadTracks(withMediaType: .audio)
            guard !audio.isEmpty else { throw Problem("视频没有音轨。") }
            guard audio.count == 1 else { throw Problem("暂不分析含多条音轨的视频。") }
            track = audio.first
        }
        guard let track else { throw Problem("找不到音轨。") }
        try Task.checkCancellation()
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                       duration: CMTime(seconds: 2.25, preferredTimescale: 600))
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        guard reader.canAdd(output) else { throw Problem("设备无法解码此音轨。") }
        reader.add(output)
        guard reader.startReading() else { throw Problem("无法读取本地音轨。") }
        defer { if reader.status == .reading { reader.cancelReading() } }
        var analysis = PlaybackSpectrum()
        var bytesRead = 0
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard pts.isFinite, let format = CMSampleBufferGetFormatDescription(sample),
                  let stream = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
                  stream.mFormatID == kAudioFormatLinearPCM,
                  stream.mBitsPerChannel == 32,
                  stream.mFormatFlags & kAudioFormatFlagIsFloat != 0,
                  stream.mFormatFlags & (kAudioFormatFlagIsNonInterleaved | kAudioFormatFlagIsBigEndian) == 0,
                  (1...8).contains(stream.mChannelsPerFrame),
                  stream.mBytesPerFrame == stream.mChannelsPerFrame * 4,
                  let buffer = CMSampleBufferGetDataBuffer(sample) else {
                throw Problem("音轨格式不支持频谱分析。")
            }
            let size = CMBlockBufferGetDataLength(buffer)
            guard size > 0, size <= 4 << 20, size % Int(stream.mBytesPerFrame) == 0,
                  bytesRead + size <= 16 << 20 else { throw Problem("音轨采样量超出限制。") }
            bytesRead += size
            var values = [Float](repeating: 0, count: size / 4)
            let status = values.withUnsafeMutableBytes { raw -> OSStatus in
                guard let address = raw.baseAddress else { return -1 }
                return CMBlockBufferCopyDataBytes(buffer, atOffset: 0, dataLength: size, destination: address)
            }
            guard status == 0, analysis.append(values, channels: Int(stream.mChannelsPerFrame),
                                                rate: stream.mSampleRate, time: pts) else {
                throw Problem("音轨采样不完整。")
            }
        }
        try Task.checkCancellation()
        guard reader.status == .completed else { throw Problem("本次音轨读取中断。") }
        return analysis.frames
    }
}

struct MovieSpectrumView: View {
    let player: AVPlayer
    let file: URL?
    let playing: Bool
    @AppStorage("playback.spectrum") private var enabled = false
    @AppStorage("playback.hue") private var hue = 0.48
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var bands: [Double] = []
    @State private var failure: String?
    @State private var retry = 0
    @State private var loading = false
    private var active: Bool { enabled && playing && file != nil && !lowPower && phase == .active }

    private struct Request: Equatable {
        let active: Bool
        let file: URL?
        let attempt: Int
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("本地视频频谱", isOn: $enabled)
            if !enabled {
                Text("已关闭，不读取音轨。")
            } else if file == nil {
                Text("仅支持已保存的本机视频文件。")
            } else if lowPower {
                Text("低电量模式下已暂停分析。")
            } else if !active {
                Text("播放时显示首声道的实时频带。")
            } else if let failure {
                Text(failure)
                Button("重试分析") { retry += 1 }.buttonStyle(.borderless)
            } else if loading {
                ProgressView("读取本地音轨")
            } else if bands.isEmpty {
                Text("当前时段没有可用的音轨采样。")
            } else {
                chart
                HStack {
                    Text("首声道 · 低频")
                    Spacer()
                    if bands.allSatisfy({ $0 == 0 }) { Text("静音或低于显示范围") }
                    Spacer()
                    Text("高频")
                }.foregroundStyle(.secondary)
            }
        }
        .font(.footnote)
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: DispatchQueue.main)) { _ in lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
        .task(id: Request(active: active, file: file, attempt: retry), priority: .utility) {
            bands = []
            failure = nil
            loading = false
            guard active, let file, file.isFileURL else { return }
            do { try await analyze(file) }
            catch {
                guard !Task.isCancelled else { return }
                loading = false
                bands = []
                failure = (error as? Problem)?.message ?? "音轨读取失败，请检查本地文件。"
            }
        }
    }

    private var chart: some View {
        Canvas { context, size in
            let step = size.width / CGFloat(max(bands.count, 1))
            for (i, level) in bands.enumerated() where level > 0 {
                let height = CGFloat(level) * size.height
                let bar = CGRect(x: CGFloat(i) * step + 1, y: size.height - height,
                                 width: max(1, step - 2), height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: 2),
                             with: .color(Color(hue: hue, saturation: 0.72, brightness: 0.72)))
            }
        }
        .frame(height: 56)
        .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
        .accessibilityLabel("视频首声道频谱，按频率从低到高排列")
    }

    private func analyze(_ file: URL) async throws {
        let decoder = SpectrumDecoder(file: file)
        var frames: [PlaybackSpectrum.Frame] = []
        var start = -3.0
        while !Task.isCancelled {
            let time = player.currentTime().seconds
            guard time.isFinite, time >= 0, player.timeControlStatus == .playing else {
                bands = []
                try await Task.sleep(for: .milliseconds(180))
                continue
            }
            if time < start || time >= start + 2 {
                // The overlap keeps the last valid measurement on screen
                // during normal refill. Never carry it across a seek.
                let rollover = frames.last(where: { $0.covers(time) })
                start = max(0, time - 0.1)
                loading = rollover == nil
                bands = rollover?.levels ?? []
                frames = try await decoder.slice(from: start)
                try Task.checkCancellation()
                loading = false
            }
            let actual = player.currentTime().seconds
            bands = player.timeControlStatus == .playing ? (frames.last(where: { $0.covers(actual) })?.levels ?? []) : []
            try await Task.sleep(for: .milliseconds(reduceMotion ? 500 : 125))
        }
    }
}
