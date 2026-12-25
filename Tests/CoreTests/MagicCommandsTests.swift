import Foundation
import XCTest
@testable import ClipCore

final class MagicCommandsTests: XCTestCase {
    func testExistingBindingsAndContextIsolationSurviveRoundTrip() throws {
        let old = Data(#"{"assignments":{"列表单击":"搜索","阅读双击":"导出 ZIP","多选左扫":"星标"},"disabled":{"列表":["收录"]}}"#.utf8)
        var map = MagicMap.load(old)
        XCTAssertEqual(map.binding(.list,.tap),.search)
        XCTAssertEqual(map.binding(.reading,.twice),.export)
        XCTAssertFalse(map.enabled(.add,in:.list))
        map.position(MagicAnchor(x:0.2,y:0.8),in:.reading)
        map.apply(.browse,in:.search)
        map.bind(.favorite,to:.upRight,in:.reading)
        map.apply(.standard,in:.selection)
        let restored = try JSONDecoder().decode(MagicMap.self,from:JSONEncoder().encode(map))
        XCTAssertEqual(restored.binding(.list,.tap),.search)
        XCTAssertFalse(restored.enabled(.add,in:.list))
        XCTAssertEqual(restored.binding(.search,.tap),.random)
        XCTAssertEqual(restored.binding(.selection,.left),.review)
        XCTAssertEqual(restored.binding(.reading,.twice),.export)
        XCTAssertEqual(restored.anchor(.reading,leading:true),MagicAnchor(x:0.2,y:0.8))
        XCTAssertEqual(restored.anchor(.editing,leading:true),MagicAnchor(x:0,y:1))
        XCTAssertEqual(restored.binding(.reading,.upRight),.favorite)
    }

    func testCardinalFallbackAndExplicitDiagonalCommands() {
        var map = MagicMap()
        XCTAssertEqual(map.swipe(.list,dx:8,dy:9),.none)
        XCTAssertEqual(map.swipe(.list,dx:34,dy: -30),.tasks)
        XCTAssertEqual(map.swipe(.list,dx:30,dy: -34),.menu)
        map.bind(.categories,to:.upRight,in:.list)
        map.bind(.none,to:.downLeft,in:.list)
        XCTAssertEqual(map.swipe(.list,dx:34,dy: -30),.categories)
        XCTAssertEqual(map.swipe(.list,dx:34,dy: -8),.tasks)
        XCTAssertEqual(map.swipe(.list,dx: -25,dy:26),.none)
        XCTAssertEqual(map.swipe(.search,dx: -25,dy:26),.close)
        XCTAssertEqual(map.swipe(.search,dx:Double.nan,dy:26),.none)
    }

    func testSlotsAreUniqueAndEditorCannotEscapeWithoutDraftActions() {
        var map = MagicMap()
        map.apply(.organize,in:.selection)
        map.setSlot(0,to:.export,in:.selection)
        XCTAssertEqual(map.shortcuts(.selection),[.export,.favorite,.organize,.unread])
        XCTAssertFalse(map.menu(.read,in:.selection).contains(.export))
        map.show(.export,false,in:.selection)
        XCTAssertEqual(map.shortcuts(.selection)[0],MagicCommand.none)
        XCTAssertEqual(map.binding(.selection,.triple),.export)
        map.setSlot(2,to:.export,in:.selection)
        XCTAssertTrue(map.enabled(.export,in:.selection))
        XCTAssertTrue(map.menu(.organize,in:.selection).contains(.organize))
        map.move(.organize,up:true,in:.selection)
        XCTAssertEqual(map.modules(.selection).first,.organize)
        XCTAssertEqual(map.modules(.reading).first,.capture)
        map.showModule(.read,false,in:.selection)
        XCTAssertTrue(map.menu(.read,in:.selection).isEmpty)
        XCTAssertFalse(map.shortcuts(.selection).contains(.export))
        XCTAssertTrue(map.enabled(.export,in:.reading))
        map.bind(.close,to:.tap,in:.bodyEditor)
        map.setSlot(2,to:.random,in:.bodyEditor)
        XCTAssertEqual(map.binding(.bodyEditor,.tap),.hideKeyboard)
        XCTAssertEqual(map.shortcuts(.bodyEditor)[2],MagicCommand.none)
        for preset in MagicPreset.available(.bodyEditor) {
            map.apply(preset,in:.bodyEditor)
            for gesture in MagicTrigger.allCases {
                let action = map.binding(.bodyEditor,gesture)
                XCTAssertTrue(action.module == .draft || [.axis,.none,.menu].contains(action))
            }
        }
        XCTAssertEqual(map.binding(.editing,.tap),.menu)
        XCTAssertEqual(map.binding(.bodyEditor,.tap),.saveDraft)
    }

    func testPositionTracksSafePaneKeyboardAndDockingWithoutChangingSavedPoint() {
        let screen = MagicBounds(width:390,height:820,size:60,left:0,right:0,top:64,bottom:98)
        let keyboard = MagicBounds(width:390,height:820,size:60,left:0,right:0,top:64,bottom:398)
        let corner = MagicAnchor(x:1,y:1)
        XCTAssertEqual(screen.center(corner).y,682)
        XCTAssertEqual(keyboard.center(corner).y,382)
        let moved = screen.moved(corner,dx: -200,dy: -289)
        XCTAssertEqual(screen.center(moved).x,150,accuracy:0.001)
        XCTAssertEqual(moved.y,0.5,accuracy:0.001)
        XCTAssertEqual(moved.snapped(.edge),MagicAnchor(x:0,y:0.5))
        XCTAssertEqual(moved.snapped(.free),moved)
        let top = screen.moved(moved,dx: -10000,dy: -10000)
        XCTAssertEqual(screen.center(top).x,40)
        XCTAssertEqual(screen.center(top).y,104)
        let narrow = MagicBounds(width:48,height:40,size:70,left:0,right:0,top:0,bottom:0)
        XCTAssertEqual(narrow.center(corner).x,24)
        XCTAssertEqual(narrow.center(corner).y,20)
        XCTAssertEqual(narrow.moved(moved,dx:100,dy:100),moved)
    }
}
