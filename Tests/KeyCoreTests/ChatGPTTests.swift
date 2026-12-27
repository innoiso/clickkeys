import XCTest
@testable import KeyCore

final class ChatGPTTests: XCTestCase {
    static let starter: StarterLibrary = {
        let path = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/Shortcuts.tsv")
        return StarterLibrary(contents: try! String(contentsOf:path,encoding:.utf8))
    }()
    let id = ChatGPTBindings.bundleID
    var app: AppIndex { Self.starter.apps[id]! }
    func resolve(_ slot: Int, _ index: AppIndex) -> Command? {
        Matcher.match(ClickTarget("AXButton",chatNumber:slot),app:index)
    }

    func testNumberFamiliesRemainDistinctAfterMenuRefresh() {
        XCTAssertEqual(app.commands.count,75)
        let keys = ChatGPTBindings()
        let fresh = Self.starter.refreshed(id:id,name:app.name,menu:[
            Command("New Chat","File",Shortcut.parse("⌘N")!)
        ])
        for base in [app,fresh] {
            let adjusted = keys.applying(to:base,defaults:app)
            XCTAssertEqual(adjusted.live,base.live)
            for i in 1...9 {
                XCTAssertEqual(resolve(i,adjusted)?.shortcut.symbols,"⌃\(i)")
                XCTAssertEqual(adjusted.lookup("Focus Tab \(i)")?.shortcut.symbols,"⌘\(i)")
                XCTAssertEqual(adjusted.lookup("Go to Recent Chat \(i)")?.shortcut.symbols,
                               i <= 6 ? "⌥⌘\(i)" : nil)
            }
            XCTAssertEqual(adjusted.lookup("New Chat")?.shortcut.symbols,"⌘N")
        }
    }

    func testSwapAndManualSelection() {
        let config = "[desktop]\nprimary-number-shortcut-target = \"sidebar\" # preset\n"
        let auto = ChatGPTBindings(desktopConfig:config)
        XCTAssertEqual(auto.effective,.sidebar)
        let alternate = auto.applying(to:app,defaults:app)
        for i in 1...9 {
            XCTAssertEqual(resolve(i,alternate)?.shortcut.symbols,"⌘\(i)")
            XCTAssertEqual(alternate.lookup("Focus Tab \(i)")?.shortcut.symbols,"⌃\(i)")
        }
        XCTAssertEqual(alternate.lookup("Go to Recent Chat 6")?.shortcut.symbols,"⌥⌘6")
        let forced = ChatGPTBindings(mode:.tabs,desktopConfig:config)
        let reset = forced.applying(to:alternate,defaults:app)
        XCTAssertEqual(reset.commands,app.commands)
        XCTAssertEqual(ChatGPTBindings(desktopConfig:"[another]\nprimary-number-shortcut-target = 'sidebar'").effective,.tabs)
        XCTAssertEqual(ChatGPTBindings(desktopConfig:"desktop.primary-number-shortcut-target = 'sidebar'").effective,.sidebar)
        XCTAssertEqual(ChatGPTBindings(desktopConfig:"[desktop]\n# primary-number-shortcut-target = 'sidebar'").effective,.tabs)
    }

    func testRemapsDisabledAndConflictingShortcuts() {
        let data = Data(#"""
        [{"command":"thread2","key":"CmdOrCtrl+Shift+J"},
         {"command":"thread3","key":null},
         {"command":"thread4","key":"Ctrl+K Ctrl+P"},
         {"command":"other","key":"Control+5"},
         {"command":"thread6","key":"Command+1"},
         {"command":"recentThread1","key":"Command+F10"},
         {"command":"focusTab7","key":null}]
        """#.utf8)
        let settings = ChatGPTBindings(keybindings:data)
        let adjusted = settings.applying(to:app,defaults:app)
        XCTAssertEqual(resolve(2,adjusted)?.shortcut.symbols,"⇧⌘J")
        XCTAssertEqual(resolve(2,adjusted)?.origin,.configured)
        for n in [3,4,5] { XCTAssertNil(resolve(n,adjusted)) }
        XCTAssertEqual(resolve(6,adjusted)?.shortcut.symbols,"⌘1")
        XCTAssertNil(adjusted.lookup("Focus Tab 1"))
        XCTAssertNil(adjusted.lookup("Focus Tab 7"))
        XCTAssertEqual(adjusted.lookup("Go to Recent Chat 1")?.shortcut.symbols,"⌘F10")
        XCTAssertEqual(ChatGPTBindings().applying(to:adjusted,defaults:app).commands,app.commands)
    }

    func testPrivateLabelIsNeverUsedForNumberedHint() {
        let malicious = ["New Chat","Private title (⌘T)"]
        let target = ClickTarget("AXButton",labels:malicious,keyShortcuts:"Meta+Enter",chatNumber:4)
        let hint = Matcher.match(target,app:app)
        XCTAssertEqual(hint?.title,"Go to Chat 4")
        XCTAssertEqual(hint?.shortcut.symbols,"⌃4")
        XCTAssertNil(Matcher.match(target,app:Self.starter.apps["com.google.Chrome"]!))
        for i in [-1,0,10,17] {
            XCTAssertNil(Matcher.match(ClickTarget("AXButton",labels:malicious,chatNumber:i),app:app))
        }
        XCTAssertNil(Matcher.match(ClickTarget("AXButton",enabled:false,chatNumber:1),app:app))
        XCTAssertNil(Matcher.match(ClickTarget("AXTextField",chatNumber:1),app:app))
        XCTAssertNil(Matcher.match(ClickTarget("AXButton",labels:["Unpin chat"]),app:app))
        XCTAssertNil(Matcher.match(ClickTarget("AXButton",labels:["Archive chat"]),app:app))
    }

    func testSidebarAcrossGroupsIncludesClippedRowsAndSkipsNestedControls() {
        // Two expanded sections, one repeated element, an empty section,
        // pinned chat actions, and a non-chat list above the pinned rows.
        typealias N = ChatSidebar.Node<Int>
        let tree: [Int:N] = [
            0:.container([50,51,52,53]),50:.container([54,55]),54:.other,55:.other,
            51:.container([56,57]),56:.other,57:.container([101,102,103]),
            101:.container([1]),102:.container([2]),103:.container([3]),
            52:.container([]),53:.container([3,4,5,6,7,8,9,10,11])
        ]
        func number(_ i: Int) -> Int? {
            ChatSidebar.number(of:i,in:0,equal:==) { node in tree[node] ?? .thread }
        }
        for i in 1...9 { XCTAssertEqual(number(i),i) }
        for i in [0,10,11,54,56,99] { XCTAssertNil(number(i)) }
        XCTAssertNil(ChatSidebar.number(of:2,in:0,equal:==) { $0 == 0 ? .container([1,2]) : nil })
        XCTAssertNil(ChatSidebar.number(of:2,in:0,equal:==) { .container([$0]) })
    }

    func testSeventeenPinnedRowsStopOnTheNinth() {
        for i in 1...17 {
            var visits = 0
            let n = ChatSidebar.number(of:i,in:0,equal:==) { node -> ChatSidebar.Node<Int> in
                visits += 1
                return node == 0 ? .container(Array(1...17)) : .thread
            }
            XCTAssertEqual(n,i < 10 ? i : nil)
            XCTAssertLessThanOrEqual(visits,10)
        }
        let classes = ["sidebar-item","data-[app-action-sidebar-thread-selected=true]:selected"]
        XCTAssertTrue(ChatSidebar.isThread("AXButton",classes:classes))
        XCTAssertFalse(ChatSidebar.isThread("AXGroup",classes:classes))
        XCTAssertFalse(ChatSidebar.isThread("AXButton",classes:["sidebar-item","context-menu-focus"]))
        XCTAssertFalse(ChatSidebar.isThread("AXButton",classes:["Button"]))
    }

    func testSearchAndMenuPrecedence() {
        let row = SearchRow(app:app,command:resolve(3,app)!)
        for query in ["chatgpt thread 3","sidebar ctrl+3","chatgpt ⌃3","control 3"] {
            XCTAssertTrue(row.matches(SearchRow.terms(query)),query)
        }
        XCTAssertFalse(row.matches(SearchRow.terms("cmd+3")))
        let live = Command("Go to Chat 3","View",Shortcut.parse("⌥⇧3")!)
        let fresh = Self.starter.refreshed(id:id,name:app.name,menu:[live])
        XCTAssertEqual(resolve(3,ChatGPTBindings().applying(to:fresh,defaults:app)),live)
    }

    func testDotUsesConfiguredKeyAndTabsToggleUsesSameShortcutInBothStates() throws {
        let data = Data(#"[{"command":"openOrbit","key":"Command+F2"},{"command":"globalDictationSingleTap","key":"Command+."}]"#.utf8)
        let automatic = ChatGPTBindings(keybindings:data)
        let fresh = Self.starter.refreshed(id:id,name:"ChatGPT",menu:[Command("New Chat","File",Shortcut.parse("⌘N")!)])
        let index = automatic.applying(to:fresh,defaults:app)
        for label in ["Nimbus","Nimbus, unread","My Dot","Your dot","Open your dot","Nimbus (⌘F2)"] {
            let action = try XCTUnwrap(ChatGPTBindings.action(labels:[label],role:"AXButton",classes:["sidebar-item"], dotNames:["Nimbus"]))
            let hit = ClickTarget("AXButton",chatAction:action)
            let command = try XCTUnwrap(Matcher.match(hit,app:index))
            XCTAssertEqual(command.shortcut.symbols,"⌘F2")
            XCTAssertEqual(command.origin,.configured)
            XCTAssertTrue(SearchRow(app:index,command:command).matches(SearchRow.terms("dot cmd+f2")))
            XCTAssertNil(Matcher.match(hit,app:Self.starter.apps["com.apple.finder"]!))
        }
        for label in ["Show tabs","Hide tabs","Show tabs, 2 open tabs","Show tabs (⇧⌘B)"] {
            let action = try XCTUnwrap(ChatGPTBindings.action(labels:[label],role:"AXButton",classes:[]))
            let result = Matcher.match(ClickTarget("AXButton",chatAction:action),app:index)
            XCTAssertEqual(result?.title,"Show or Hide Tabs")
            XCTAssertEqual(result?.shortcut.symbols,"⇧⌘B")
        }
        for label in ["Nimbus","Open other dots","Close panel","Show tabs for another app"] {
            XCTAssertNil(ChatGPTBindings.action(labels:[label],role:"AXButton",classes:[]))
        }
        XCTAssertNil(ChatGPTBindings.action(labels:["Nimbus"],role:"AXButton",
                                           classes:["sidebar-item","data-[app-action-sidebar-thread-selected=true]"], dotNames:["Nimbus"]))
        XCTAssertNil(ChatGPTBindings.action(labels:["Show tabs"],role:"AXTextField",classes:[]))
    }

    func testNamelessDotButtonAndRightPanelCheckbox() throws {
        let path = ["AXGroup","AXList","AXGroup","AXLandmarkNavigation"]
        XCTAssertTrue(ChatSidebar.isDotLauncher(parents:path,listItems:1))
        XCTAssertFalse(ChatSidebar.isDotLauncher(parents:path,listItems:2))
        XCTAssertFalse(ChatSidebar.isDotLauncher(parents:["AXGroup","AXLandmarkNavigation"],listItems:1))
        XCTAssertFalse(ChatSidebar.isDotLauncher(parents:["AXGroup","AXList","AXGroup","AXGroup","AXLandmarkNavigation"],listItems:1))
        XCTAssertFalse(ChatSidebar.isDotLauncher(parents:["AXGroup","AXList","AXGroup","AXWebArea"],listItems:1))
        for label in ["Show tabs","Hide tabs"] {
            let action = try XCTUnwrap(ChatGPTBindings.action(labels:[label,label],role:"AXCheckBox",classes:[]))
            let command = Matcher.match(ClickTarget("AXCheckBox",chatAction:action),app:app)
            XCTAssertEqual(command?.shortcut.symbols,"⇧⌘B")
        }
    }

    func testNonNumericOverridesDoNotSwapWithChatPreset() {
        let data = Data(#"[{"command":"openOrbit","key":null},{"command":"stepWorkspaceLayout","key":"Control+Shift+B"}]"#.utf8)
        let keys = ChatGPTBindings(mode:.sidebar,keybindings:data)
        let index = keys.applying(to:app,defaults:app)
        XCTAssertNil(index.lookup("Open My Dot"))
        XCTAssertEqual(index.lookup("Show Tabs")?.shortcut.symbols,"⌃⇧B")
        XCTAssertEqual(index.lookup("Hide Tabs")?.shortcut.symbols,"⌃⇧B")
        XCTAssertEqual(index.lookup("Go to Chat 2")?.shortcut.symbols,"⌘2")
        let preset = ChatGPTBindings(mode:.sidebar).applying(to:app,defaults:app)
        XCTAssertEqual(preset.lookup("Open My Dot")?.shortcut.symbols,"⌘.")
        XCTAssertEqual(preset.lookup("Show Tabs")?.shortcut.symbols,"⇧⌘B")
    }

    func testBackAndForwardFollowLiveMenuAndRespectDisabledState() throws {
        for (label, key) in [("Back","⌘["),("Forward","⌘]")] {
            let action = try XCTUnwrap(ChatGPTBindings.action(labels:[label],role:"AXButton",classes:[]))
            let target = ClickTarget("AXButton",chatAction:action)
            XCTAssertEqual(Matcher.match(target,app:app)?.shortcut.symbols,key)
            let updated = Command(label,"View",Shortcut.parse("⌥⌘J")!)
            let menu = Self.starter.refreshed(id:id,name:app.name,menu:[updated])
            XCTAssertEqual(Matcher.match(target,app:menu),updated)
            XCTAssertNil(Matcher.match(ClickTarget("AXButton",enabled:false,chatAction:action),app:app))
            XCTAssertNil(ChatGPTBindings.action(labels:[label],role:"AXLink",classes:[]))
        }
    }
}
