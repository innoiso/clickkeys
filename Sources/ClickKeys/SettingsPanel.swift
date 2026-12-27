import AppKit
import ServiceManagement
import KeyCore

final class SettingsPanel: NSWindow {
    private unowned let app: AppDelegate
    private let whereTo = NSPopUpButton()
    private let howLong = NSPopUpButton()
    private let chatKeys = NSPopUpButton()
    private let chatNote = UI.label("",size:12.5,color:.secondaryLabelColor)
    private lazy var chatDemo = UI.button("Preview",icon:"play",target:self,#selector(previewChat))
    private let quiet = NSButton(checkboxWithTitle:"Wait 45 seconds before repeating the same click hint",target:nil,action:nil)
    private let login = NSButton(checkboxWithTitle:"Open ClickKeys at login",target:nil,action:nil)
    private let times: [TimeInterval] = [1.3,2.4,4,6]
    private let scope = NSPopUpButton()
    private let position = NSPopUpButton()
    private let badgeTime = NSPopUpButton()
    private let selected = UI.label("",size:12.5,weight:.medium,color:.secondaryLabelColor)
    private lazy var choose = UI.button("Choose…",icon:"checklist",target:self,#selector(pick))
    private lazy var badgeDemo = UI.button("Preview",icon:"play",target:self,#selector(previewBadge))
    private var picker: ConfirmationPicker?

    init(app: AppDelegate) {
        self.app = app
        let height = 638
        super.init(contentRect:NSRect(x:0,y:0,width:482,height:height),styleMask:[.titled,.closable],
                   backing:.buffered,defer:false)
        title = "ClickKeys Settings"
        isReleasedWhenClosed = false
        let view = contentView!
        func place(_ v:NSView,_ x:Int,_ top:Int,_ width:Int,_ h:Int) {
            v.frame = NSRect(x:x,y:height-top-h,width:width,height:h)
            view.addSubview(v)
        }
        func popup(_ button:NSPopUpButton,_ label:String,_ items:[String],_ top:Int,_ action:Selector,
                   accessibility:String? = nil) {
            place(UI.label(label),24,top+5,200,20)
            button.addItems(withTitles:items)
            button.setAccessibilityLabel(accessibility ?? label)
            button.target = self
            button.action = action
            place(button,219,top,243,30)
        }
        func note(_ text:String,_ top:Int,_ h:Int) {
            let label = NSTextField(wrappingLabelWithString:text)
            label.font = .systemFont(ofSize:12.5)
            label.textColor = .secondaryLabelColor
            place(label,24,top,434,h)
        }
        place(UI.label("Click hints",size:16,weight:.semibold),24,18,295,23)
        let demo = UI.button("Try a hint",icon:"cursorarrow.click",target:app,#selector(AppDelegate.demo))
        place(demo,340,12,123,34)
        popup(whereTo,"Show hints",["Near the pointer","Bottom of the display"],50,#selector(save))
        popup(howLong,"Keep visible for",["1.3 seconds","2.4 seconds","4 seconds","6 seconds"],
              86,#selector(save),accessibility:"Click hint duration")
        quiet.target = self
        quiet.action = #selector(save)
        place(quiet,22,120,438,24)
        login.target = self
        login.action = #selector(changeLogin)
        place(login,22,146,438,24)
        place(Separator(),24,182,434,1)

        place(UI.label("Keyboard confirmations",size:16,weight:.semibold),24,200,313,23)
        badgeDemo.setAccessibilityLabel("Preview the keyboard confirmation badge")
        place(badgeDemo,351,194,112,34)
        popup(scope,"Confirm",ConfirmationSettings.Scope.allCases.map(\.label),
              233,#selector(saveConfirmations),accessibility:"Shortcuts to confirm")
        place(selected,24,272,308,19)
        choose.setAccessibilityLabel("Choose shortcuts to confirm")
        place(choose,339,265,124,33)
        popup(position,"Show badge",ConfirmationSettings.Position.allCases.map(\.label),
              304,#selector(saveConfirmations),accessibility:"Confirmation badge position")
        popup(badgeTime,"Keep visible for",ConfirmationSettings.durations.map {
            $0 == 2 ? "2 seconds" : "\($0) seconds"
        },340,#selector(saveConfirmations),accessibility:"Confirmation duration")
        note("A checkmark means ClickKeys recognized the keys. The app may still be loading. Pause or mute an app to silence both kinds of feedback.",378,39)
        place(Separator(),24,426,434,1)

        place(UI.label("ChatGPT Desktop",size:15,weight:.semibold),24,446,184,22)
        chatKeys.addItems(withTitles:["Automatic","Control (⌃) for chats","Command (⌘) for chats"])
        chatKeys.setAccessibilityLabel("ChatGPT sidebar shortcut preset")
        chatKeys.toolTip = "Automatic follows ChatGPT’s numbered shortcut preset."
        chatKeys.target = self
        chatKeys.action = #selector(changeChatKeys)
        place(chatKeys,219,441,243,30)
        place(chatNote,24,476,310,20)
        place(UI.label("Changes ClickKeys only.",size:12,color:.secondaryLabelColor),24,497,305,18)
        chatDemo.setAccessibilityLabel("Preview a ChatGPT sidebar hint")
        place(chatDemo,351,476,112,34)
        place(Separator(),24,528,434,1)
        place(UI.label("Privacy",size:14,weight:.semibold),24,544,400,22)
        note("ClickKeys checks menus, clicked controls and ChatGPT shortcut settings locally. Confirmations match key codes and modifiers in eligible apps. No typed text, input history or network access.",572,60)
        center()
        refresh()
    }
    func refresh() {
        refreshChatKeys()
        whereTo.selectItem(at:app.centered ? 1 : 0)
        howLong.selectItem(at:times.firstIndex(of:app.duration) ?? 1)
        quiet.state = app.quiet ? .on : .off
        let status = SMAppService.mainApp.status
        login.state = status == .enabled ? .on : .off
        login.title = status == .requiresApproval ? "Allow ClickKeys in Login Items…" : "Open ClickKeys at login"
    }

    private var dot: Command? { app.library.apps[ChatGPTBindings.bundleID]?.lookup(ChatGPTBindings.Action.dot.rawValue) }
    private var firstChoice: Command? {
        if app.confirmations.selected.contains(ConfirmationSettings.myDot), let dot { return dot }
        for index in app.library.apps.values.sorted(by: { $0.name < $1.name }) {
            if let command = index.commands.first(where: {
                app.confirmations.selected.contains(ConfirmationSettings.actionID(appID:index.id, command:$0))
            }) { return ConfirmationSettings.displayCommand(command,in:index.id) }
        }
        return nil
    }
    func refreshConfirmations() {
        let options = app.confirmations
        let active = options.scope != .off
        scope.selectItem(at:ConfirmationSettings.Scope.allCases.firstIndex(of:options.scope) ?? 0)
        position.selectItem(at:ConfirmationSettings.Position.allCases.firstIndex(of:options.position) ?? 0)
        badgeTime.selectItem(at:ConfirmationSettings.durations.firstIndex(of:options.duration) ?? 1)
        position.isEnabled = active
        badgeTime.isEnabled = active
        badgeDemo.isEnabled = active
        choose.isEnabled = options.scope == .selected
        selected.toolTip = nil
        switch options.scope {
        case .off: selected.stringValue = "Keyboard confirmations are off."
        case .chatGPT: selected.stringValue = "Recognized shortcuts in ChatGPT only"
        case .all: selected.stringValue = "Recognized shortcuts in unmuted apps"
        case .selected:
            if options.selected.isEmpty { selected.stringValue = "Choose a shortcut to start." }
            else if options.selected.count == 1, let command = firstChoice {
                selected.stringValue = "\(command.title)   \(command.shortcut.symbols)"
            } else {
                selected.stringValue = "\(options.selected.count) selected"
            }
            selected.toolTip = selected.stringValue
        }
    }
    @objc private func previewBadge() {
        if app.confirmations.scope == .selected, let command = firstChoice { app.showConfirmation(command) }
        else if let command = dot ?? chatPreview { app.showConfirmation(command) }
    }
    @objc private func saveConfirmations() {
        var options = app.confirmations
        options.scope = ConfirmationSettings.Scope.allCases[scope.indexOfSelectedItem]
        options.position = ConfirmationSettings.Position.allCases[position.indexOfSelectedItem]
        options.duration = ConfirmationSettings.durations[badgeTime.indexOfSelectedItem]
        app.setConfirmations(options)
    }
    @objc private func pick() {
        let picker = ConfirmationPicker(app:app)
        self.picker = picker
        beginSheet(picker) { [weak self] result in
            guard let self, let sheet = self.picker else { return }
            if result == .OK {
                var value = self.app.confirmations
                value.selected = sheet.choices
                self.app.setConfirmations(value)
            }
            self.picker = nil
        }
        picker.focusSearch()
    }
    func refreshChatKeys() {
        refreshConfirmations()
        let library = app.library
        chatKeys.selectItem(at:ChatGPTBindings.Preset.allCases.firstIndex(of:library.chatMode) ?? 0)
        let chatFirst = library.chatBindings.effective == .sidebar
        chatNote.stringValue = chatFirst ? "Chats  ⌘1–⌘9     Tabs  ⌃1–⌃9" : "Chats  ⌃1–⌃9     Tabs  ⌘1–⌘9"
        chatDemo.isEnabled = chatPreview != nil
    }
    private var chatPreview: Command? {
        guard let chat = app.library.apps[ChatGPTBindings.bundleID] else { return nil }
        return (1...9).lazy.compactMap { chat.lookup("Go to Chat \($0)") }.first
    }
    @objc private func previewChat() {
        if let command = chatPreview { app.preview(command) }
    }
    @objc private func changeChatKeys() {
        let index = chatKeys.indexOfSelectedItem
        guard ChatGPTBindings.Preset.allCases.indices.contains(index) else { return }
        app.library.setChatMode(ChatGPTBindings.Preset.allCases[index])
    }
    @objc private func save() {
        app.centered = whereTo.indexOfSelectedItem == 1
        if times.indices.contains(howLong.indexOfSelectedItem) { app.duration = times[howLong.indexOfSelectedItem] }
        app.quiet = quiet.state == .on
    }
    @objc private func changeLogin() {
        do {
            if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            else if login.state == .on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            let alert = NSAlert(error:error)
            alert.beginSheetModal(for:self)
        }
        refresh()
    }
}
