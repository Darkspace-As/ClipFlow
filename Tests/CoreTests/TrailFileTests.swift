import Foundation
import XCTest
import Intake
@testable import ClipCore

final class TrailFileTests:XCTestCase {
    private func sample(_ contents:String) -> Data {
        Data("""
        <gpx version="1.1" creator="AllTrails.com" xmlns="http://www.topografix.com/GPX/1/1">
        <metadata><name><![CDATA[Coastal Trail]]></name><link href="https://www.alltrails.com"/></metadata>
        \(contents)</gpx>
        """.utf8)
    }

    func testTrackUsesNoCoordinatesInPreviewAndNoDistanceAcrossGaps() throws {
        let track = sample("""
        <wpt lat="1" lon="1"><name>Address</name></wpt>
        <trk><trkseg><trkpt lat="0" lon="0"/><trkpt lat="0" lon="0.01"/></trkseg>
        <trkseg><trkpt lat="30.12345" lon="40"/><trkpt lat="30.13345" lon="40"/></trkseg></trk>
        """)
        let parsed = try XCTUnwrap(TrailFile(track))
        XCTAssertEqual(parsed.metres,2224)
        XCTAssertEqual(parsed.points,4)
        XCTAssertEqual(parsed.sections,2)
        var clip = Clip()
        parsed.apply(to:&clip)
        XCTAssertEqual(clip.title,"Coastal Trail")
        XCTAssertEqual(clip.platform,"AllTrails")
        XCTAssertFalse(clip.markdown.contains("30.12345") || clip.markdown.contains("Address"))
        XCTAssertNil(clip.original)
        XCTAssertNil(clip.sourceID)
        let other = String(decoding:track,as:UTF8.self).replacingOccurrences(of:"www.alltrails.com",with:"www.alltrails.com.example.org")
        XCTAssertFalse(try XCTUnwrap(TrailFile(Data(other.utf8))).allTrails)
    }

    func testRejectsAmbiguousAndInvalidGPXButPreservesTheOriginal() async throws {
        let path = "<rte><rtept lat='0' lon='0'/><rtept lat='1' lon='2'/></rte>"
        let invalid = sample(path+path)
        for data in [invalid, sample(path.replacingOccurrences(of:"'1'",with:"'91'")),
                     sample(path.replacingOccurrences(of:"'2'",with:"'nan'")),
                     Data("<!DOCTYPE gpx>".utf8)+sample(path), sample("<trk/>")] {
            XCTAssertNil(TrailFile(data))
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let inbox = Inbox(root:root), library = Library(inbox:inbox)
        let receipt = try inbox.start()
        let file = root.appendingPathComponent("ambiguous.gpx")
        try invalid.write(to:file)
        try receipt.copy(file)
        try receipt.commit()
        try FileManager.default.removeItem(at:file)
        let clip = try await library.prepare(receipt.input)
        XCTAssertEqual(clip.bodyResult,.failed)
        XCTAssertEqual(clip.assets.first?.role,.document)
        let saved = try await library.save(clip)
        let pathInBundle = try XCTUnwrap(saved.assets.first?.path)
        XCTAssertEqual(try Data(contentsOf:library.saved(saved.id).appendingPathComponent(pathInBundle)),invalid)
    }
}
