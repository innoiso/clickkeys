import XCTest
@testable import KeyCore

final class LocalConfigurationTests: XCTestCase {
    let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    let appID = "org.example.canvas"
    let previewID = "org.example.canvas.preview"

    func config() throws -> LocalConfiguration {
        try LocalConfiguration.load(from: root.appendingPathComponent("Examples/config.example.json"), optional:false)
    }
    func library(_ config: LocalConfiguration) throws -> StarterLibrary {
        let path = root.appendingPathComponent("Resources/Shortcuts.tsv")
        return StarterLibrary(contents:try String(contentsOf:path,encoding:.utf8),configuration:config)
    }
    func testNoConfigIsValidAndDoesNotInventApps() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let blank = try LocalConfiguration.load(from:path)
        XCTAssertTrue(blank.profiles.isEmpty)
        XCTAssertEqual(blank.delayedControls,[ChatGPTBindings.bundleID])
        XCTAssertEqual(try library(blank).apps.count,10)
        XCTAssertNil(try library(blank).apps[appID])
        XCTAssertThrowsError(try LocalConfiguration.load(from:path,optional:false))
    }
    func testSharedProfilesAreIndependentAndTemplatesExpand() throws {
        let local = try config(), source = try library(local)
        XCTAssertEqual(source.apps.count,12)
        for id in [appID,previewID] {
            let app = try XCTUnwrap(source.apps[id])
            XCTAssertEqual(app.name,id == appID ? "Example Canvas" : "Example Canvas Preview")
            XCTAssertEqual(app.commands.count,5)
            XCTAssertEqual(app.lookup("Quit " + app.name)?.menu, app.name)
            XCTAssertEqual(app.lookup("New Board")?.shortcut.symbols,"⌘N")
            XCTAssertEqual(app.lookup("Focus Canvas")?.shortcut.symbols,"F6")
            XCTAssertEqual(app.lookup("Boards")?.origin,.standard)
            XCTAssertEqual(app.lookup("New Board")?.origin,.bundled)
        }
        let custom = Command("New Board","File",Shortcut.parse("⌥⌘X")!)
        let live = source.refreshed(id:appID,name:"Example Canvas",menu:[custom])
        XCTAssertEqual(live.lookup("New Board"),custom)
        XCTAssertNil(live.lookup("Find"))
        XCTAssertEqual(live.lookup("Boards")?.shortcut.symbols,"⌘1")
        XCTAssertEqual(source.apps[previewID]?.lookup("New Board")?.shortcut.symbols,"⌘N")
    }
    func testProfileRulesAreScopedByBundleAndRole() throws {
        let local = try config(), source = try library(local)
        for id in [appID,previewID] {
            let app = try XCTUnwrap(source.apps[id])
            func match(_ role:String,_ label:String) -> String? {
                Matcher.match(ClickTarget(role,labels:[label]),app:app,configuration:local)?.shortcut.symbols
            }
            XCTAssertEqual(match("AXButton","Add board"),"⌘N")
            XCTAssertEqual(match("AXLink","Open boards"),"⌘1")
            XCTAssertNil(match("AXLink","Add board"))
            XCTAssertNil(match("AXTextField","Add board"))
            XCTAssertEqual(match("AXSearchField","Find cards"),"⌘F")
            XCTAssertNil(Matcher.match(ClickTarget("AXButton",labels:["Add board"]),app:app))
            XCTAssertNil(Matcher.match(ClickTarget("AXTextField",subrole:"AXSecureTextField",
                                                   labels:["Find cards"]),app:app,configuration:local))
            XCTAssertNil(Matcher.match(ClickTarget("AXButton",labels:["Add board"],enabled:false),
                                       app:app,configuration:local))
        }
    }
    func testLocalNamesStayInSidebarAndAreSearchable() throws {
        let local = try config(), source = try library(local)
        let app = try XCTUnwrap(source.apps[ChatGPTBindings.bundleID])
        let dot = try XCTUnwrap(app.lookup("Open My Dot"))
        XCTAssertTrue(SearchRow(app:app,command:dot).matches(SearchRow.terms("Nimbus")))
        for label in ["Nimbus","Nimbus, unread","Nimbus · Personal","Open Nimbus","Nimbus (⌘F8)"] {
            XCTAssertEqual(ChatGPTBindings.action(labels:[label],role:"AXButton",classes:["sidebar-item"],
                                                  dotNames:local.dotNames),.dot)
            XCTAssertNil(ChatGPTBindings.action(labels:[label],role:"AXButton",classes:[],dotNames:local.dotNames))
            XCTAssertNil(ChatGPTBindings.action(labels:[label],role:"AXButton",classes:["sidebar-item"]))
        }
        XCTAssertNil(ChatGPTBindings.action(labels:["Nimbus"],role:"AXButton",
            classes:["sidebar-item","data-[app-action-sidebar-thread-selected=true]"],dotNames:local.dotNames))
    }
    func testConfiguredRetriesAreScopedToASingleClick() throws {
        let local = try config()
        var click = Press(at:.zero,time:1,delayedControls:local.delayedControls)
        XCTAssertTrue(click.canResolveBeforeRelease(in:appID,now:1.02))
        XCTAssertFalse(click.canResolveBeforeRelease(in:"org.example.unrelated",now:1.02))
        click.release(at:.zero,time:1.1)
        XCTAssertTrue(click.canRecheckControl(in:appID,now:1.15))
        XCTAssertTrue(click.canRecheckControl(in:previewID,now:1.15))
        XCTAssertTrue(click.accept(now:1.16,menu:false))
        XCTAssertFalse(click.canRecheckControl(in:appID,now:1.17))
        var other = Press(at:.zero,time:1)
        other.release(at:.zero,time:1.1)
        XCTAssertFalse(other.canRecheckControl(in:appID,now:1.15))
    }
    func testConfiguredShortcutCanReplaceFallbackButLiveMenuWins() throws {
        let json = #"{"version":1,"profiles":[{"apps":{"com.google.Chrome":"Chrome"},"shortcuts":[{"title":"New Tab","keys":"Cmd+Shift+Y"}],"linkLabels":["New Tab"]}]}"#
        let local = try LocalConfiguration(data:Data(json.utf8)), source = try library(local)
        let app = try XCTUnwrap(source.apps["com.google.Chrome"])
        XCTAssertEqual(app.lookup("New Tab")?.shortcut.symbols,"⇧⌘Y")
        XCTAssertNil(Matcher.match(ClickTarget("AXLink",labels:["New Tab"],insideWeb:true),app:app,configuration:local))
        let menu = Command("New Tab","File",Shortcut.parse("⌘T")!)
        XCTAssertEqual(source.refreshed(id:app.id,name:app.name,menu:[menu]).lookup("New Tab"),menu)
    }
    func testInvalidFilesFailAsAWhole() throws {
        let cases = [
            "{}", "false", #"{"version":2}"#, #"{"version":1,"profiels":[]}"#,
            #"{"version":1,"dotNames":["  "]}"#,
            #"{"version":1,"profiles":[{"apps":{}}]}"#,
            #"{"version":1,"profiles":[{"apps":{"com.apple.Passwords":"Excluded"}}]}"#,
            #"{"version":1,"profiles":[{"apps":{"org.example.app":"Editor"},"retryControl":true}]}"#,
            #"{"version":1,"profiles":[{"apps":{"org.example.app":"Editor"},"shortcuts":[{"title":"Save","keys":"Cmd+X Cmd+Y"}]}]}"#,
            #"{"version":1,"profiles":[{"apps":{"org.example.app":"Editor"},"shortcuts":[{"title":"Save","keys":"Cmd+S","source":"typo"}]}]}"#,
            #"{"version":1,"profiles":[{"apps":{"org.example.app":"One"}},{"apps":{"org.example.app":"Two"}}]}"#,
            #"{"version":1,"profiles":[{"apps":{"org.example.app":"One"},"aliases":{"Open":"A","OPEN":"B"}}]}"#
        ]
        for source in cases { XCTAssertThrowsError(try LocalConfiguration(data:Data(source.utf8)),source) }
        XCTAssertThrowsError(try LocalConfiguration(data:Data(repeating:32,count:512*1024+1)))
    }
    func testRefusesDirectoriesAndSymlinks() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:temp) }
        let file = temp.appendingPathComponent("test.json"), link = temp.appendingPathComponent("link.json")
        try Data(#"{"version":1}"#.utf8).write(to:file)
        try FileManager.default.createSymbolicLink(at:link,withDestinationURL:file)
        XCTAssertNoThrow(try LocalConfiguration.load(from:file))
        XCTAssertThrowsError(try LocalConfiguration.load(from:link))
        XCTAssertThrowsError(try LocalConfiguration.load(from:temp))
    }
}
