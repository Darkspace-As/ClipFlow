import Foundation
import XCTest
@testable import ClipCore

final class PlaybackTests: XCTestCase {
    func testMixedQueueResumesSelectionWithoutAnyPlaybackInstruction() throws {
        let id = UUID()
        let text = PlaybackKey(id)
        let movie = PlaybackKey(id, video: UUID())
        let next = PlaybackKey(UUID())
        var queue = PlaybackQueue()
        XCTAssertTrue(queue.add(text, select: true))
        queue.record(343)
        XCTAssertTrue(queue.add(movie, select: true))
        queue.record(18.5)
        XCTAssertFalse(queue.add(text, select: false))
        XCTAssertTrue(queue.add(next, select: false))
        XCTAssertEqual(queue.neighbor(-1), text)
        XCTAssertEqual(queue.neighbor(1), next)
        XCTAssertNil(queue.neighbor(Int.max))
        let data = try queue.serialized(resume: true)
        var restored = PlaybackQueue.restored(data, resume: true)
        XCTAssertEqual(restored.current, movie)
        XCTAssertEqual(restored.offset(duration: 40), 18.5)
        restored.record(.infinity)
        XCTAssertEqual(restored.offset(duration: 40), 18.5)
        XCTAssertEqual(restored.offset(duration: 15), 0)
        restored.remove(movie)
        XCTAssertEqual(restored.current, next)
        restored.remove(next)
        XCTAssertEqual(restored.current, text)
        XCTAssertEqual(restored.offset(duration: 1000), 343)
        restored.forgetProgress()
        XCTAssertEqual(restored.offset(duration: 1000), 0)
        let disabled = PlaybackQueue.restored(data, resume: false)
        XCTAssertEqual(disabled.entries, [text, movie, next])
        XCTAssertNil(disabled.current)
        let privateData = try queue.serialized(resume: false)
        XCTAssertEqual(PlaybackQueue.restored(privateData, resume: true), disabled)
        XCTAssertTrue(PlaybackQueue.restored(Data("broken".utf8), resume: true).entries.isEmpty)
    }

    func testOnlySavedVisibleLocalVideosCanResolve() {
        var clip = Clip()
        clip.assets = [Asset(role: .video, order: 0, path: "assets/1.mov", result: .saved)]
        let key = PlaybackKey(clip.id, video: clip.assets[0].id)
        XCTAssertTrue(key.accepts(clip))
        XCTAssertNil(key.spectrumFileSize(in: clip))
        clip.assets[0].size = 123
        XCTAssertEqual(key.spectrumFileSize(in: clip), 123)
        clip.assets[0].source = "https://example.org/movie.mp4"
        XCTAssertNil(key.spectrumFileSize(in: clip))
        clip.assets[0].source = nil
        for path in ["https://example.org/movie.mp4", "assets/../1.mov", "assets/1.m3u8", "assets/1.jpg"] {
            clip.assets[0].path = path
            XCTAssertFalse(key.accepts(clip))
        }
        clip.assets[0].path = "assets/1.mp4"
        clip.assets[0].result = .remote
        XCTAssertFalse(key.accepts(clip))
        clip.assets[0].result = .saved
        clip.assets[0].role = .cover
        XCTAssertFalse(key.accepts(clip))
        clip.assets[0].role = .video
        clip.personal.hidden = true
        XCTAssertFalse(key.accepts(clip))
        clip.personal.hidden = false
        clip.personal.trashedAt = Date()
        XCTAssertFalse(key.accepts(clip))
    }

    func testNarrationKeepsComposedCharactersAndOmitsLocalPathsAndRawLinks() throws {
        let repeated = String(repeating: "前文👩🏽‍💻。e\u{301}尾段", count: 190)
        let doc = Narration(markdown: "# 第一节\n\n![封面](assets/0.png)\n\n[正文](https://example.org)\n\n" + repeated)
        let expected = "第一节\n\n正文\n\n" + repeated
        XCTAssertEqual(doc.length, expected.utf16.count)
        var cursor = 0, all = ""
        while let part = doc.passage(from: cursor) {
            guard !part.isEmpty else { return XCTFail("朗读游标未前进") }
            cursor += part.utf16.count
            XCTAssertEqual(cursor, doc.boundary(cursor))
            all += part
        }
        XCTAssertEqual(all, expected)
        let offset = ("第一节\n\n正文\n\n前文" as NSString).length
        XCTAssertEqual(doc.boundary(offset + 1), offset)
        XCTAssertNil(doc.passage(from: Int.max))
        XCTAssertNil(Narration(markdown: "![图](assets/0.jpg)").passage(from: 0))
    }
}

final class PlaybackSpectrumTests: XCTestCase {
    func testSilenceAndImpulseAcrossPresentationTimestamps() throws {
        // Numeric FFT fixtures only. No sound file, audio output or recording.
        var analysis = PlaybackSpectrum()
        let zeros = [Float](repeating: 0, count: 512)
        XCTAssertTrue(analysis.append(zeros, channels: 1, rate: 44100, time: 4))
        XCTAssertTrue(analysis.frames.isEmpty)
        XCTAssertTrue(analysis.append(zeros, channels: 1, rate: 44100, time: 4 + 512.0 / 44100))
        let silent = try XCTUnwrap(analysis.frames.first)
        XCTAssertTrue(silent.levels.allSatisfy { $0 == 0 })
        XCTAssertTrue(silent.covers(4.1))
        XCTAssertFalse(silent.covers(4.125))
        var impulse = [Float](repeating: 0, count: 2048)
        impulse[1024] = 1
        XCTAssertTrue(analysis.append(impulse, channels: 2, rate: 44100, time: 8))
        let frame = try XCTUnwrap(analysis.frames.last)
        XCTAssertEqual(frame.start, 8)
        XCTAssertEqual(frame.levels.count, 16)
        XCTAssertTrue(frame.levels.allSatisfy { $0.isFinite && $0 > 0 && $0 <= 1 })
        // A center impulse has unit DFT magnitude outside DC and its nearest bins.
        XCTAssertEqual(frame.levels[8], 1 + 20 * log10(4.0 / 1024.0) / 72, accuracy: 0.00001)
        XCTAssertFalse(frame.covers(7.999))
    }

    func testGapsDoNotJoinUnrelatedBuffersOrInventBars() throws {
        var analysis = PlaybackSpectrum()
        XCTAssertFalse(analysis.append([0], channels: 2, rate: 44100, time: 0))
        XCTAssertFalse(analysis.append([0], channels: 1, rate: .infinity, time: 0))
        XCTAssertFalse(analysis.append([.nan], channels: 1, rate: 44100, time: 0))
        let partial = [Float](repeating: 0, count: 512)
        XCTAssertTrue(analysis.append(partial, channels: 1, rate: 44100, time: 1))
        XCTAssertTrue(analysis.append(partial, channels: 1, rate: 44100, time: 9))
        XCTAssertTrue(analysis.frames.isEmpty)
        var other = [Float](repeating: 0, count: 2048)
        other[1025] = 1
        XCTAssertTrue(analysis.append(other, channels: 2, rate: 48000, time: 12))
        let firstChannel = try XCTUnwrap(analysis.frames.first)
        XCTAssertTrue(firstChannel.levels.allSatisfy { $0 == 0 })
    }
}
