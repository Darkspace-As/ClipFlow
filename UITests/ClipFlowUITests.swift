import XCTest

final class ClipFlowUITests:XCTestCase {
    @MainActor func testDistinctHomeLayouts() {
        continueAfterFailure = false
        let app = XCUIApplication()
        for (theme,layout) in [("浮光","瀑布流"),("留白","时间线"),("素纸","列表"),("脉动","卡片")] {
            app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN",
                                   "-flow.family",theme,"-flow.layout.浮光","瀑布流",
                                   "-flow.layout","宫格"]
            app.launch()
            let shelf = app.scrollViews["home." + theme + "." + layout].firstMatch
            XCTAssertTrue(shelf.waitForExistence(timeout:25),app.debugDescription)
            let tabs = ["收藏","分类","搜索","magic.action"]
            for id in tabs {
                XCTAssertTrue(app.descendants(matching:.any).matching(identifier:id).firstMatch.exists,app.debugDescription)
            }
            app.terminate()
        }
    }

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
        func capture(_ name:String) {
            let attachment = XCTAttachment(screenshot:app.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        let save = find("capture.save")
        XCTAssertTrue(save.waitForExistence(timeout:20),app.debugDescription)
        capture("收录预览")
        save.tap()
        XCTAssertTrue(find("shelf.open").waitForExistence(timeout:30),app.debugDescription)
        app.terminate()
        app.launch()
        let item = find("shelf.open")
        XCTAssertTrue(item.waitForExistence(timeout:20),app.debugDescription)
        find("搜索").tap()
        let query = find("library.query")
        XCTAssertTrue(query.waitForExistence(timeout:15),app.debugDescription)
        query.tap()
        query.typeText("qzx" + token)
        XCTAssertTrue(app.staticTexts["没有匹配的收藏"].waitForExistence(timeout:15),app.debugDescription)
        find("library.clear").tap()
        XCTAssertTrue(find("shelf.open").waitForExistence(timeout:15),app.debugDescription)
        if find("library.done").isHittable { find("library.done").tap() }
        find("收藏").tap()
        XCTAssertTrue(item.waitForExistence(timeout:15),app.debugDescription)
        capture("重启后的收藏")
        item.tap()
        let title = find("reader.title")
        XCTAssertTrue(title.waitForExistence(timeout:20),app.debugDescription)
        XCTAssertEqual(title.label,token)
        capture("阅读页")
        func reveal(_ id:String) -> XCUIElement {
            let control = find(id)
            for _ in 0..<4 {
                if control.waitForExistence(timeout:1), control.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(control.isHittable,app.debugDescription)
            return control
        }
        reveal("reader.source").tap()
        reveal("reader.verifyOffline").tap()
        XCTAssertTrue(find("reader.offlineOK").waitForExistence(timeout:15),app.debugDescription)
        capture("本机快照校验")
    }

    @MainActor func testEmptyFolderSurvivesRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        func tap(_ identifier:String) {
            let control = app.descendants(matching:.any).matching(identifier:identifier).firstMatch
            XCTAssertTrue(control.waitForExistence(timeout:20),app.debugDescription)
            control.tap()
        }
        let name = String(Int(Date().timeIntervalSince1970 * 1000))
        app.launch()
        tap("分类")
        tap("organization.manage")
        tap("organization.create.固定文件夹")
        let field = app.textFields["organization.name"]
        XCTAssertTrue(field.waitForExistence(timeout:10))
        field.tap()
        field.typeText(name)
        tap("organization.save")
        let closed = XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:field)
        wait(for:[closed],timeout:10)
        app.terminate()
        app.launch()
        tap("分类")
        let folder = app.buttons[name]
        XCTAssertTrue(folder.waitForExistence(timeout:20),app.debugDescription)
        XCTAssertEqual(folder.value as? String,"0")
        folder.tap()
        XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout:10))
    }
}
