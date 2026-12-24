import XCTest

final class ClipFlowUITests:XCTestCase {
    @MainActor func testSaveAndReopen() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let token = String(Int(Date().timeIntervalSince1970))
        func find(_ id:String) -> XCUIElement {
            app.descendants(matching:.any).matching(identifier:id).firstMatch
        }
        let addButton = find("magic.action")
        XCTAssertTrue(addButton.waitForExistence(timeout:40),app.debugDescription)
        addButton.tap()
        let field = find("capture.input")
        XCTAssertTrue(field.waitForExistence(timeout:40),app.debugDescription)
        field.tap()
        field.typeText(token)
        find("capture.add").tap()
        let preview = find("capture.preview")
        XCTAssertTrue(preview.waitForExistence(timeout:30),app.debugDescription)
        preview.tap()
        let save = find("capture.save")
        XCTAssertTrue(save.waitForExistence(timeout:20),app.debugDescription)
        save.tap()
        XCTAssertTrue(find("shelf.open").waitForExistence(timeout:30),app.debugDescription)
        app.terminate()
        app.launch()
        let item = find("shelf.open")
        XCTAssertTrue(item.waitForExistence(timeout:20),app.debugDescription)
        item.tap()
        let title = find("reader.title")
        XCTAssertTrue(title.waitForExistence(timeout:20),app.debugDescription)
        XCTAssertEqual(title.label,token)
    }
}
