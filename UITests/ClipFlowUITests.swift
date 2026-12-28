import XCTest

final class ClipFlowUITests:XCTestCase {
    @MainActor func testDockMotion() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN","-flow.family","浮光"]
        app.launchEnvironment["CF_PREVIEW"] = "glass"
        app.launch()
        func control(_ id:String) -> XCUIElement {
            let v = app.descendants(matching:.any).matching(identifier:id).firstMatch
            XCTAssertTrue(v.waitForExistence(timeout:25),app.debugDescription)
            return v
        }
        for id in ["文件夹","搜索","首页"] {
            app.tabBars.buttons[id].tap()
            Thread.sleep(forTimeInterval:1.1)
        }
        let left = app.coordinate(withNormalizedOffset:CGVector(dx:0.01,dy:0.46))
        left.press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.7,dy:0.46)))
        XCTAssertTrue(app.buttons["回收站"].waitForExistence(timeout:8))
        app.buttons["关闭"].firstMatch.tap()
        app.buttons["设置"].firstMatch.tap()
        XCTAssertTrue(app.buttons["关闭"].firstMatch.waitForExistence(timeout:8))
        app.buttons["关闭"].firstMatch.tap()
        control("magic.action").tap()
        let field = control("link.input")
        Thread.sleep(forTimeInterval:1.5)
        if app.buttons["Continue"].exists { app.buttons["Continue"].tap() }
        var keyboardGap:CGFloat?
        if app.keyboards.firstMatch.exists {
            // XCTest can report only the chevron glyph. The 50pt glass bar
            // extends 25pt below its center. Keyboard may exclude the
            // system suggestion row from Keyboard (52pt on our iOS 26 fixture).
            let close = control("link.close")
            XCTAssertLessThan(abs(close.frame.midY - field.frame.midY),8)
            keyboardGap = app.keyboards.firstMatch.frame.minY - (close.frame.midY + 25)
        }
        XCTAssertFalse(app.navigationBars["收录"].exists)
        control("link.close").tap()
        control("magic.action").doubleTap()
        XCTAssertTrue(app.buttons["查看星标"].waitForExistence(timeout:5))
        app.coordinate(withNormalizedOffset:CGVector(dx:0.3,dy:0.22)).tap()
        control("magic.action").press(forDuration:1.85)
        XCTAssertTrue(app.buttons["随机阅读"].waitForExistence(timeout:10))
        if let gap = keyboardGap {
            XCTAssertTrue((gap >= -1 && gap <= 14) || (gap >= 47 && gap <= 64),"Unexpected keyboard inset: \(gap)")
        } else { XCTFail("未检测到软件键盘") }
    }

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
            let tabs = ["首页","文件夹","搜索","magic.action"]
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
        let field = find("link.input")
        XCTAssertTrue(field.waitForExistence(timeout:20),app.debugDescription)
        XCTAssertFalse(find("capture.add").exists)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout:20))
        field.typeText("https://example.org/?clip=" + token)
        func capture(_ name:String) {
            let attachment = XCTAttachment(screenshot:app.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        let dismissed = XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:field)
        wait(for:[dismissed],timeout:40)
        XCTAssertTrue(find("shelf.open").waitForExistence(timeout:90),app.debugDescription)
        app.terminate()
        app.launch()
        let item = find("shelf.open")
        XCTAssertTrue(item.waitForExistence(timeout:20),app.debugDescription)
        app.tabBars.buttons["搜索"].tap()
        let query = find("library.query")
        XCTAssertTrue(query.waitForExistence(timeout:15),app.debugDescription)
        query.tap()
        query.typeText("qzx" + token)
        XCTAssertTrue(app.staticTexts["没有匹配的收藏"].waitForExistence(timeout:15),app.debugDescription)
        find("library.clear").tap()
        XCTAssertTrue(find("shelf.open").waitForExistence(timeout:15),app.debugDescription)
        if find("library.done").isHittable { find("library.done").tap() }
        app.tabBars.buttons["首页"].tap()
        XCTAssertTrue(item.waitForExistence(timeout:15),app.debugDescription)
        capture("重启后的收藏")
        item.tap()
        let title = find("reader.title")
        XCTAssertTrue(title.waitForExistence(timeout:20),app.debugDescription)
        XCTAssertFalse(title.label.isEmpty)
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
        app.tabBars.buttons["文件夹"].tap()
        tap("magic.action")
        let field = app.textFields["organization.name"]
        XCTAssertTrue(field.waitForExistence(timeout:10))
        field.tap()
        field.typeText(name)
        tap("organization.save")
        let closed = XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == false"),object:field)
        wait(for:[closed],timeout:10)
        app.terminate()
        app.launch()
        app.tabBars.buttons["文件夹"].tap()
        let folder = app.buttons[name]
        XCTAssertTrue(folder.waitForExistence(timeout:20),app.debugDescription)
        XCTAssertEqual(folder.value as? String,"0")
        folder.tap()
        XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout:10))
    }
}
