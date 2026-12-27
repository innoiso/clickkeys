import CoreGraphics
import XCTest
@testable import KeyCore

final class ConfirmationTests: XCTestCase {
    let id = ChatGPTBindings.bundleID
    var chat: AppIndex { ChatGPTTests.starter.apps[id]! }
    private var keys: ConfirmationKeys {
        var keys = ConfirmationKeys()
        keys.add(code:18,normal:"1",shifted:"!")
        keys.add(code:11,normal:"b",shifted:"B")
        keys.add(code:17,normal:"t",shifted:"T")
        keys.add(code:47,normal:".",shifted:">")
        keys.add(code:24,normal:"=",shifted:"+")
        keys.add(code:33,normal:"[",shifted:"{")
        keys.add(code:30,normal:"]",shifted:"}")
        return keys
    }
    private func dot(_ value:String) -> AppIndex {
        let data = Data("[{\"command\":\"openOrbit\",\"key\":\(value)}]".utf8)
        return ChatGPTBindings(keybindings:data).applying(to:chat,defaults:chat)
    }
    private func entry(_ label: String, _ combo: String) -> Command {
        Command(label,"File",Shortcut.parse(combo,allowBareKey:true)!)
    }
    func testDefaultOnlyConfirmsConfiguredMyDot() {
        let settings = ConfirmationSettings()
        XCTAssertEqual(settings.scope,.selected)
        XCTAssertEqual(settings.selected,[ConfirmationSettings.myDot])
        XCTAssertEqual(settings.position,.topRight)
        XCTAssertEqual(settings.duration,0.7)
        let app = dot("\"Command+F2\"")
        let table = ConfirmationTable(app:app,settings:settings,keys:keys)
        XCTAssertEqual(table.commands.count,1)
        XCTAssertFalse(table.accepts([]))
        XCTAssertFalse(table.accepts(.maskControl))
        XCTAssertFalse(table.accepts([.maskShift,.maskCommand]))
        for flags:CGEventFlags in [.maskCommand,[.maskCommand,.maskSecondaryFn],
                                   [.maskCommand,.maskAlphaShift,.maskNumericPad]] {
            XCTAssertTrue(table.accepts(flags))
            XCTAssertEqual(table.match(code:120,flags:flags,isRepeat:false),app.lookup("Open My Dot"))
            XCTAssertNil(table.match(code:120,flags:flags,isRepeat:true))
            XCTAssertEqual(table.match(code:120,flags:flags,isRepeat:false)?.title,"Open My Dot")
        }
        XCTAssertNil(table.match(code:120,flags:[.maskCommand,.maskShift],isRepeat:false))
        XCTAssertNil(table.match(code:120,flags:.maskAlternate,isRepeat:false))
        XCTAssertNil(table.match(code:120,flags:[],isRepeat:false))
        XCTAssertNil(table.match(code:47,flags:.maskCommand,isRepeat:false))
        XCTAssertNil(table.match(code:17,flags:.maskCommand,isRepeat:false))
    }
    func testRebindingAndDisablingMyDot() {
        let settings = ConfirmationSettings()
        let custom = ConfirmationTable(app:dot("\"Cmd+Shift+F3\""),settings:settings,keys:keys)
        XCTAssertNil(custom.match(code:120,flags:.maskCommand,isRepeat:false))
        XCTAssertEqual(custom.match(code:99,flags:[.maskCommand,.maskShift],isRepeat:false)?.title,"Open My Dot")
        for raw in ["null","\"Cmd+K Cmd+F2\"","\"b\"","\"Shift+b\""] {
            XCTAssertTrue(ConfirmationTable(app:dot(raw),settings:settings,keys:keys).isEmpty)
        }
        let original = ConfirmationTable(app:chat,settings:settings,keys:keys)
        XCTAssertEqual(original.match(code:47,flags:.maskCommand,isRepeat:false)?.title,"Open My Dot")
    }
    func testMutePrivateAndScope() {
        var c = ConfirmationSettings()
        let chrome = ChatGPTTests.starter.apps["com.google.Chrome"]!
        XCTAssertTrue(ConfirmationTable(app:chrome,settings:c,keys:keys).isEmpty)
        c.scope = .off
        XCTAssertTrue(ConfirmationTable(app:chat,settings:c,keys:keys).isEmpty)
        c.scope = .chatGPT
        XCTAssertTrue(ConfirmationTable(app:chrome,settings:c,keys:keys).isEmpty)
        XCTAssertFalse(ConfirmationTable(app:chat,settings:c,keys:keys).isEmpty)
        c.scope = .all
        let table = ConfirmationTable(app:chrome,settings:c,keys:keys)
        XCTAssertEqual(table.match(code:17,flags:.maskCommand,isRepeat:false)?.title,"New Tab")
        XCTAssertTrue(ConfirmationTable(app:chrome,settings:c,keys:keys,muted:[chrome.id]).isEmpty)
        for name in ["com.apple.systempreferences","com.1password.1password","local.clickkeys.mac",""] {
            let privateApp = AppIndex(id:name,name:"Private",commands:chat.commands)
            XCTAssertTrue(ConfirmationTable(app:privateApp,settings:c,keys:keys).isEmpty)
        }
        c.scope = .selected
        c.selected = []
        XCTAssertTrue(ConfirmationTable(app:chat,settings:c,keys:keys).isEmpty)
    }
    func testOnlyTheSelectedAppAndVariant() {
        let a = entry("Eject","⌘T"), b = entry("Eject","⌥⌘T")
        let first = AppIndex(id:"org.example.editor",name:"Example Editor",commands:[a,b])
        let second = AppIndex(id:"org.example.editor.dev",name:"Example Editor Dev",commands:[a,b])
        var c = ConfirmationSettings()
        c.selected = [ConfirmationSettings.actionID(appID:first.id,command:a)]
        let table = ConfirmationTable(app:first,settings:c,keys:keys)
        XCTAssertEqual(table.match(code:17,flags:.maskCommand,isRepeat:false),a)
        XCTAssertNil(table.match(code:17,flags:[.maskCommand,.maskAlternate],isRepeat:false))
        XCTAssertTrue(ConfirmationTable(app:second,settings:c,keys:keys).isEmpty)
    }
    func testChatGPTBothDirectionsAndToggle() {
        var c = ConfirmationSettings()
        c.scope = .chatGPT
        let table = ConfirmationTable(app:chat,settings:c,keys:keys)
        XCTAssertEqual(table.match(code:33,flags:.maskCommand,isRepeat:false)?.title,"Back")
        XCTAssertEqual(table.match(code:30,flags:.maskCommand,isRepeat:false)?.title,"Forward")
        let tabs = table.match(code:11,flags:[.maskShift,.maskCommand],isRepeat:false)
        XCTAssertEqual(tabs?.title,"Show or Hide Tabs")
        c.scope = .selected
        c.selected = [ConfirmationSettings.actionID(appID:id,command:chat.lookup("Hide Tabs")!)]
        XCTAssertEqual(ConfirmationTable(app:chat,settings:c,keys:keys).commands,[tabs!])
    }
    func testNumberedChatFollowsChangedPreset() {
        var c = ConfirmationSettings()
        c.selected = [ConfirmationSettings.actionID(appID:id,command:chat.lookup("Go to Chat 1")!)]
        let first = ConfirmationTable(app:chat,settings:c,keys:keys)
        XCTAssertEqual(first.match(code:18,flags:.maskControl,isRepeat:false)?.title,"Go to Chat 1")
        XCTAssertNil(first.match(code:18,flags:.maskCommand,isRepeat:false))
        let switched = ChatGPTBindings(mode:.sidebar).applying(to:chat,defaults:chat)
        let second = ConfirmationTable(app:switched,settings:c,keys:keys)
        XCTAssertNil(second.match(code:18,flags:.maskControl,isRepeat:false))
        XCTAssertEqual(second.match(code:18,flags:.maskCommand,isRepeat:false)?.title,"Go to Chat 1")
    }
    func testNoTypingOrAmbiguousMatches() {
        var options = ConfirmationSettings()
        options.scope = .all
        let app = AppIndex(id:"org.example",name:"Example",commands:[
            entry("One","⌘B"),entry("Two","⌘B"),entry("Typing","b"),entry("Shift","⇧T"),
            entry("Period","."),entry("Plus","⌘+"),entry("Focus","F6"),entry("Turn","⌘→")
        ])
        let table = ConfirmationTable(app:app,settings:options,keys:keys)
        XCTAssertNil(table.match(code:11,flags:.maskCommand,isRepeat:false))
        XCTAssertNil(table.match(code:11,flags:[],isRepeat:false))
        XCTAssertNil(table.match(code:17,flags:.maskShift,isRepeat:false))
        XCTAssertNil(table.match(code:47,flags:[],isRepeat:false))
        XCTAssertNil(table.match(code:24,flags:.maskCommand,isRepeat:false))
        XCTAssertEqual(table.match(code:24,flags:[.maskCommand,.maskShift],isRepeat:false)?.title,"Plus")
        XCTAssertEqual(table.match(code:97,flags:.maskSecondaryFn,isRepeat:false)?.title,"Focus")
        XCTAssertEqual(table.match(code:124,flags:[.maskCommand,.maskSecondaryFn,.maskNumericPad],isRepeat:false)?.title,"Turn")
    }
    func testFnArrowsCannotMasqueradeAsPlainArrows() {
        var options = ConfirmationSettings()
        options.scope = .all
        let app = AppIndex(id:"org.example",name:"Example",commands:[
            entry("Resize","fn⌃→"),entry("Navigate","⌃→"),entry("Emoji","fnB")
        ])
        let table = ConfirmationTable(app:app,settings:options,keys:keys)
        let flags:CGEventFlags = [.maskControl,.maskSecondaryFn,.maskNumericPad]
        XCTAssertFalse(table.accepts([]))
        XCTAssertTrue(table.accepts(.maskSecondaryFn))
        XCTAssertEqual(table.match(code:124,flags:flags,isRepeat:false,fnHeld:true)?.title,"Resize")
        XCTAssertEqual(table.match(code:124,flags:flags,isRepeat:false,fnHeld:false)?.title,"Navigate")
        XCTAssertEqual(table.match(code:124,flags:.maskControl,isRepeat:false)?.title,"Navigate")
    }
    func testLayoutReloadAndExactModifiers() {
        let option = entry("Select", "⌃B")
        let app = AppIndex(id:"org.example",name:"Example",commands:[option])
        var options = ConfirmationSettings()
        options.scope = .all
        var layout = ConfirmationKeys()
        layout.add(code:17,normal:"b",shifted:"B")
        let table = ConfirmationTable(app:app,settings:options,keys:layout)
        XCTAssertEqual(table.match(code:17,flags:.maskControl,isRepeat:false),option)
        XCTAssertNil(table.match(code:11,flags:.maskControl,isRepeat:false))
        XCTAssertNil(table.match(code:17,flags:[.maskControl,.maskSecondaryFn],isRepeat:false))
        XCTAssertNil(table.match(code:17,flags:[.maskControl,.maskShift],isRepeat:false))
    }
    func testSettingsRoundTripAndEmptySelection() throws {
        let suite = "ClickKeysTests." + UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName:suite))
        defer { store.removePersistentDomain(forName:suite) }
        var c = ConfirmationSettings(defaults:store)
        XCTAssertEqual(c,ConfirmationSettings())
        c.position = .pointer
        c.scope = .off
        c.duration = 2
        c.selected.insert(ConfirmationSettings.actionID(appID:id,command:chat.lookup("Go to Chat 1")!))
        c.save(to:store)
        XCTAssertEqual(ConfirmationSettings(defaults:store),c)
        XCTAssertFalse(String(describing:store.persistentDomain(forName:suite)).contains("Go to Chat"))
        c.scope = .selected
        c.selected = []
        c.save(to:store)
        XCTAssertEqual(ConfirmationSettings(defaults:store),c)
        store.set(10,forKey:"confirmationDuration")
        store.set("unknown",forKey:"confirmationScope")
        XCTAssertEqual(ConfirmationSettings(defaults:store).duration,0.7)
        XCTAssertEqual(ConfirmationSettings(defaults:store).scope,.off)
    }
    func testBadgeRespectsMenuBarAndExternalDisplay() {
        let frame = CGRect(x:-1680,y:36,width:1680,height:980)
        let size = CGSize(width:70,height:28)
        let p = CGPoint(x:-1650,y:55)
        let corner = HintPlacement.badge(at:p,size:size,visible:frame,position:.topRight)
        XCTAssertEqual(corner.maxX,frame.maxX-16)
        XCTAssertEqual(corner.maxY,frame.maxY-14)
        XCTAssertEqual(corner.size,size)
        for position in ConfirmationSettings.Position.allCases {
            XCTAssertTrue(frame.contains(HintPlacement.badge(at:p,size:size,visible:frame,position:position)))
        }
    }
}
