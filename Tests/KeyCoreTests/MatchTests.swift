import XCTest
import CoreGraphics
@testable import KeyCore

private let library: StarterLibrary = {
    let path = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Shortcuts.tsv")
    return StarterLibrary(contents:try! String(contentsOf:path,encoding:.utf8))
}()

final class MatchTests: XCTestCase {
    func testAllStarterEntriesParse() {
        XCTAssertEqual(library.apps.count,10)
        let rows = library.apps.values.flatMap(\.commands)
        XCTAssertEqual(rows.count,753)
        for row in rows {
            XCTAssertEqual(Shortcut.parse(row.shortcut.symbols,allowBareKey:true),row.shortcut,row.signature)
            XCTAssertFalse(row.title.contains(" — "))
            XCTAssertFalse(row.title.contains("@"))
            XCTAssertFalse(row.title.contains("“"))
            XCTAssertFalse(row.menu.contains("/Users/"))
        }
    }
    func testToolbarMappingsFromTheMac() throws {
        for (id,label,expected) in [
            ("com.apple.finder","back","⌘["),("com.apple.finder","Search","⌘F"),
            ("com.apple.finder","new tab","⌘T"),("com.apple.finder","as List","⌘2"),
            ("com.apple.Terminal","new tab","⌘T"),("com.google.Chrome","Reload","⌘R"),
            ("com.google.Chrome","New tab","⌘T"),("com.apple.Preview","zoom in","⌘+"),
            ("com.apple.Preview","zoom out","⌘-"),("com.openai.codex","Hide sidebar","⇧⌘S"),
            ("com.openai.codex","New chat","⌘N"),("com.openai.codex","New tab","⌘T"),
            ("com.anthropic.claudefordesktop","Hide sidebar","⌘B"),
            ("com.microsoft.Outlook","Reply all","⇧⌘R"),
            ("com.microsoft.Outlook","New Mail","⌘N"),("com.microsoft.Outlook","Archive","⌃E"),
            ("com.microsoft.teams2","New message","⌘N"),("com.microsoft.teams2","Find in chat","⌘F"),
            ("com.microsoft.teams2","Unmute","⇧⌘M"),("com.microsoft.teams2","Turn camera on","⇧⌘O")
        ] {
            let app = try XCTUnwrap(library.apps[id])
            let match = Matcher.match(ClickTarget("AXButton",labels:[label]),app:app)
            XCTAssertEqual(match?.shortcut.symbols,expected,id+" "+label)
        }
    }
    func testLiveShortcutsSupersedeBundledKeys() {
        let command = Command("New Tab","File",Shortcut.parse("⌥⌘T")!)
        let app = library.refreshed(id:"com.google.Chrome",name:"Chrome",menu:[command])
        XCTAssertEqual(Matcher.match(ClickTarget("AXButton",labels:["New tab"]),app:app),command)
        XCTAssertNil(app.lookup("New Window"))
        XCTAssertEqual(app.lookup("Close Tab")?.origin,.standard)
        let changed = Command("Close Tab","File",Shortcut.parse("⌥⌘W")!)
        let second = library.refreshed(id:"com.google.Chrome",name:"Chrome",menu:[changed])
        XCTAssertEqual(second.lookup("Close Tab"),changed)
    }
    func testDirectMenuAndControlMetadata() {
        let app = AppIndex(id:"test.app",name:"App",commands:[])
        let menu = ClickTarget("AXMenuItem",labels:["Undo Typing"],direct:Shortcut.parse("⌘Z"))
        XCTAssertEqual(Matcher.match(menu,app:app)?.title,"Undo")
        XCTAssertEqual(Matcher.match(menu,app:app)?.shortcut.symbols,"⌘Z")
        let button = ClickTarget("AXButton",labels:["Run","Run (⌥⌘R)"])
        XCTAssertEqual(Matcher.match(button,app:app)?.shortcut.symbols,"⌥⌘R")
        let aria = ClickTarget("AXButton",labels:["Send"],keyShortcuts:"Meta+Enter Control+Enter",insideWeb:true)
        XCTAssertEqual(Matcher.match(aria,app:app)?.shortcut.symbols,"⌘↩")
        let chrome = library.apps["com.google.Chrome"]!
        XCTAssertEqual(Matcher.match(aria,app:chrome)?.shortcut.symbols,"⌘↩")
    }
    func testNumericChromeTabs() {
        let app = library.apps["com.google.Chrome"]!
        for i in 1...8 {
            XCTAssertEqual(Matcher.match(ClickTarget("AXRadioButton",tabNumber:i),app:app)?.shortcut.symbols,"⌘\(i)")
        }
        XCTAssertNil(Matcher.match(ClickTarget("AXRadioButton",tabNumber:9),app:app))
    }
    func testAmbiguousLabelsAndDisabledControls() {
        let index = AppIndex(id:"unfamiliar",name:"App",commands:[
            Command("Show","Edit",Shortcut.parse("⌘R")!),Command("Show","View",Shortcut.parse("⇧⌘K")!),
            Command("Save…","File",Shortcut.parse("⌘S")!)])
        XCTAssertNil(index.lookup("Show"))
        XCTAssertEqual(index.lookup(" save... ")?.shortcut.symbols,"⌘S")
        XCTAssertNil(Matcher.match(ClickTarget("AXButton",labels:["Save"],enabled:false),app:index))
        XCTAssertNil(Matcher.match(ClickTarget("AXButton",labels:["Save all pages for offline reading"]),app:index))
        XCTAssertNil(Matcher.match(ClickTarget("AXMenuItem",labels:["Save"],direct:Shortcut.parse("⌘S"),enabled:false),app:index))
    }
    func testSensitiveAndWebControls() {
        let chrome = library.apps["com.google.Chrome"]!
        for target in [ClickTarget("AXTextArea",labels:["New Tab"]),
                       ClickTarget("AXTextField",subrole:"AXSecureTextField",labels:["Address and search bar"]),
                       ClickTarget("AXStaticText",labels:["New Tab"]), ClickTarget("AXLink",labels:["Back"]),
                       ClickTarget("AXButton",labels:["Back"],insideWeb:true),
                       ClickTarget("AXRadioButton",labels:["Purchase"],keyShortcuts:"Delete Backspace"),
                       ClickTarget("AXTextField",labels:["Print (⌘P)"]),
                       ClickTarget("AXButton",labels:["Close"]),
                       ClickTarget("AXButton",labels:["Next"])] {
            XCTAssertNil(Matcher.match(target,app:chrome))
        }
        XCTAssertEqual(Matcher.match(ClickTarget("AXTextField",labels:["Address and search bar"]),app:chrome)?.shortcut.symbols,"⌘L")
        for id in ["com.1password.1password","com.bitwarden.desktop","com.apple.Passwords",
                   "com.apple.systempreferences","com.google.Chrome.app.x","com.agilebits.onepassword7",
                   "com.apple.loginwindow","org.keepassxc.keepassxc", AppPolicy.bundleID] {
            XCTAssertTrue(AppPolicy.isPrivate(id))
            XCTAssertNil(Matcher.match(ClickTarget("AXButton",labels:["Find (⌘F)"]),
                                       app:AppIndex(id:id,name:"Excluded",commands:[])))
        }
    }
    func testDynamicLabels() {
        XCTAssertEqual(Text.commandTitle("Undo Move of “example”"),"Undo")
        XCTAssertNil(Text.commandTitle("private — console — 77×30",path:["Window"]))
        XCTAssertNil(Text.commandTitle("https://example.com"))
        XCTAssertNil(Text.commandTitle("Open “private”"))
        XCTAssertNil(Text.commandTitle("a@b.test"))
        XCTAssertEqual(Text.commandTitle("New Tab with Profile – Personal"),"New Tab")
        XCTAssertEqual(Text.commandTitle("Copy “Example” as Pathname"),"Copy as Pathname")
    }
    func testSearch() {
        let app = library.apps["com.apple.finder"]!
        let row = SearchRow(app:app,command:app.lookup("New Folder")!)
        for keyword in ["finder folder","new folder","cmd+shift+n","⇧⌘N","File","command shift"] {
            XCTAssertTrue(row.matches(SearchRow.terms(keyword)),keyword)
        }
        XCTAssertFalse(row.matches(SearchRow.terms("Chrome")))
    }
}
