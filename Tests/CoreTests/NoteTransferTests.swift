import XCTest
import ClipCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class NoteTransferTests:XCTestCase {
    func testExplicitProjectionEncodingAndReceipt() throws {
        var clip = Clip()
        clip.title = "C++ & #存"
        clip.original = "https://example.org/?private"
        clip.markdown = "我的正文"
        clip.personal.notes = "保留在本机"
        var note = NoteTransfer(clip,source:false,personal:false)
        XCTAssertFalse(note.text.contains("private") || note.text.contains("保留在本机"))
        let url = try note.flomo()
        XCTAssertEqual(url.scheme,"flomo")
        XCTAssertEqual(URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first?.value,note.text)
        let parent = UUID().uuidString
        let request = try note.notion(parent:parent,token:"fake")
        XCTAssertEqual(request.url?.host,"api.notion.com")
        XCTAssertEqual(request.httpMethod,"POST")
        let body = try XCTUnwrap(try JSONSerialization.jsonObject(with:request.httpBody!) as? [String:Any])
        XCTAssertEqual(body["markdown"] as? String,"# " + note.text)
        XCTAssertNil(body["children"])
        XCTAssertThrowsError(try note.notion(parent:parent,token:"fake\nbad"))
        let key = note.deliveryKey(parent:parent)
        XCTAssertEqual(key,note.deliveryKey(parent:parent.lowercased()))
        note.text += " changed"
        XCTAssertNotEqual(key,note.deliveryKey(parent:parent))
        let page = try JSONSerialization.data(withJSONObject:["object":"page","id":parent])
        XCTAssertEqual(try NoteTransfer.pageID(page,status:200).uuidString,parent)
        XCTAssertThrowsError(try NoteTransfer.pageID(page,status:403))
        XCTAssertThrowsError(try NoteTransfer.pageID(Data("{}".utf8),status:200))
        note.text = String(repeating:"🚲",count:5001)
        XCTAssertThrowsError(try note.flomo())
    }
}
