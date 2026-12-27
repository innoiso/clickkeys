import XCTest
@testable import KeyCore

final class ShortcutTests: XCTestCase {
    func testCommandIsInvertedAndModifiersAreOrdered() {
        for flags in 0...31 {
            let expected = [(16,"fn"),(4,"⌃"),(2,"⌥"),(1,"⇧")].compactMap {
                flags & $0.0 != 0 ? $0.1 : nil
            }.joined() + (flags & 8 == 0 ? "⌘" : "") + "Q"
            XCTAssertEqual(Shortcut.menu(character:"q",modifiers:flags)?.symbols,expected)
        }
        XCTAssertEqual(Shortcut.menu(character:"f",modifiers:24)?.spoken,"Globe + F")
        XCTAssertEqual(Shortcut.menu(character:"E",modifiers:12)?.spoken,"Control + E")
    }
    func testPhysicalKeysAndGlyphs() {
        let cases: [(String?,Int?,Int?,Int,String)] = [
            ("\u{8}",23,51,1,"⇧⌘⌫"),("\t",2,48,13,"⌃⇧⇥"),("\r",11,36,0,"⌘↩"),
            ("",nil,123,28,"fn⌃←"),("",nil,125,29,"fn⌃⇧↓"),("\u{f703}",nil,nil,0,"⌘→"),
            (nil,107,nil,8,"⇟"),(nil,98,nil,8,"⇞"),(" ",nil,nil,2,"⌥⌘Space"),
            (nil,116,nil,8,"F6"),("",nil,120,10,"⌥F2"),(nil,nil,117,0,"⌘⌦"),
            ("\u{f70f}",nil,nil,8,"F12"),("🎤",150,128,8,"🎤"),("⌧",28,53,0,"⌘⌧"),
            (nil,135,nil,8,"F13"),("",146,nil,8,"F19"),("ß",nil,nil,0,"⌘ß")
        ]
        for (ch,g,v,m,expected) in cases {
            XCTAssertEqual(Shortcut.menu(character:ch,modifiers:m,glyph:g,virtualKey:v)?.symbols,expected)
        }
    }
    func testUnsupportedKeysAreQuiet() {
        XCTAssertNil(Shortcut.menu(character:"",modifiers:0))
        XCTAssertNil(Shortcut.menu(character:"\0",modifiers:8))
        XCTAssertNil(Shortcut.menu(character:"\u{f777}",modifiers:0))
        XCTAssertNil(Shortcut.menu(character:"a",modifiers:32))
        XCTAssertNil(Shortcut.menu(character:"c",modifiers:nil))
        XCTAssertNil(Shortcut.menu(character:nil,modifiers:8,virtualKey:2))
        XCTAssertNil(Shortcut.menu(character:"⌘",modifiers:0))
    }
    func testTooltipAndAriaSyntax() {
        for (raw,expected) in [("Meta+Shift+p","⇧⌘P"),("Command+K","⌘K"),("⌘+","⌘+"),
                               ("⌘-","⌘-"),("Ctrl+Shift+Tab","⌃⇧⇥"),("Alt+ArrowLeft","⌥←"),
                               ("Option-Command-E","⌥⌘E"),("Command + Shift + 4","⇧⌘4"),
                               ("⌘ ↩","⌘↩"),("F12","F12"),("Cmd+,","⌘,"),("fn⌃⇧→","fn⌃⇧→")] {
            XCTAssertEqual(Shortcut.parse(raw)?.symbols,expected,raw)
        }
        XCTAssertEqual(Shortcut.annotation("Search chats (⌘K)")?.label,"Search chats")
        XCTAssertEqual(Shortcut.annotation("New Tab  ⌘T")?.shortcut.symbols,"⌘T")
        XCTAssertEqual(Shortcut.annotation("Save (Command+S)")?.shortcut.symbols,"⌘S")
        XCTAssertEqual(Shortcut.annotation("⌥⌘F")?.shortcut.spoken,"Option + Command + F")
    }
    func testRejectNonShortcuts() {
        for invalid in ["Delete","A","", "hello", "F98","Command","⇧⇧A","(3)", "⌘", "⌘something", "ctrl+ctrl+s", "Save now", "Save + 1"] {
            XCTAssertNil(Shortcut.parse(invalid),invalid)
        }
        XCTAssertNil(Shortcut.annotation("New tab (pinned)"))
        XCTAssertNil(Shortcut.annotation("Terms (2026)"))
        XCTAssertNil(Shortcut.annotation("Press ⌘K while editing"))
    }
}
