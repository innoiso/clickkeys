<p align="center"><img src="Preview/Icon.png" width="108" alt=""></p>
<h1 align="center">ClickKeys</h1>
<p align="center">Learn Mac keyboard shortcuts as you click.</p>
<p align="center"><a href="#get-started">Get started</a> · <a href="#keyboard-confirmations">Confirmations</a> · <a href="Configuration.md">Personal configuration</a> · <a href="#privacy">Privacy</a></p>

Click **+** in Chrome and a small hint shows **⌘T**. Click a numbered chat in ChatGPT and the hint follows its sidebar position. Keep working as usual. The hint floats above the app, lets clicks pass through and fades away.

<p align="center">
  <img src="Preview/Shortcut.png" width="206" alt="New Tab, Command T">
  &nbsp;&nbsp;
  <img src="Preview/ChatGPT.png" width="215" alt="Go to Chat 3, Control 3">
</p>

ClickKeys runs in the menu bar on macOS 13 or later. It uses Swift and AppKit with no external dependencies, account, background service or network requests.

## Get started

### Install

Use the universal app in [Releases](../../releases/latest) for Apple silicon or Intel, or build locally with the Xcode command line tools. The downloadable app is ad-hoc signed and has no Apple notarization. If macOS blocks the download, build it from the source in this repository.

```sh
swift test
./build-app.sh
codesign --verify --strict --verbose=2 .build/ClickKeys.app
```

1. Move **ClickKeys.app** to Applications and open it. The local build is inside `.build` in this folder. You can choose **Try a hint** before granting permission.
2. In ClickKeys, choose **Open Settings…** and enable **ClickKeys** in **System Settings → Privacy & Security → Accessibility**. If needed, use **+** to select the app in Applications. [Apple’s guide to Accessibility access](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac) explains the permission.
3. When the library says **Listening for clicks**, try Chrome’s **+** button or the **List** view button in Finder. Finder should show **⌘2** with its usual bindings.
4. Close the library with **⌘W**. The square Command icon stays in the menu bar. Open the app again to bring the library back.

After updating a locally signed build, macOS may show the old switch as on while ClickKeys reports **Needs Accessibility**. Remove the old ClickKeys entry with **−** and add the new copy from Applications with **+**. Keep a single installed copy.

### Explore shortcuts

| To do this | In ClickKeys |
|---|---|
| Find a shortcut | Choose **Shortcut Library…**. Filter by app, then use **⌘F** to search by action, menu or keys such as `cmd+shift+n`. |
| Preview a click hint | Select a library row. The command itself won’t run. |
| Adjust the hint | In **Settings… → Click hints**, pick a position and duration. The default is 2.4 seconds near the pointer. |
| Reduce repetition | Enable **Wait 45 seconds** to suppress consecutive click hints for the same command. |
| Silence one app | Choose the app and select **Mute**. This stops its click hints, keyboard confirmations and menu scans. |
| Pause everything | Choose **Pause Hints** in the menu bar. The library still allows previews. |
| Refresh an app’s shortcuts | Bring the app forward and choose **Refresh Shortcuts** in ClickKeys. |
| Start at login | Enable **Open ClickKeys at login** in Settings. It’s off by default. |

## Keyboard confirmations

<img src="Preview/Confirmation.png" width="63" align="right" alt="Checkmark and Command T">

When an app takes time to respond, a small checkmark can tell you that ClickKeys recognized the keys. It appears immediately using the cached shortcut list. The app may still be loading or may ignore the command.

In **Settings… → Keyboard confirmations**, choose **Selected shortcuts → Choose…**. For example, search for `Chrome New Tab`, check that row and choose **Done**. Press **⌘T** in Chrome to see the badge. **Preview** shows the badge without running a command.

- **Selected shortcuts** starts with ChatGPT’s **Open My Dot** only. The picker also offers **Selected only** and a **My Dot only** reset. **Cancel** discards edits.
- **All ChatGPT shortcuts** and **All supported apps** cover recognized combinations in the active, unmuted app. **Off** removes the keyboard listener and keeps click hints on.
- The badge appears at the **top right** for **0.7 seconds** by default. Choose the bottom center or pointer instead, and set the duration from 0.5 to 2 seconds.
- A deliberate second press restarts the timer. Holding keys down won’t repeat it. Ordinary typing, Shift-only text and ambiguous bindings are skipped.

Each selection belongs to one app. The numbered ChatGPT actions, My Dot and the tabs toggle follow supported remaps. For other changed shortcuts, choose the new combination. Function keys may require Fn depending on your keyboard. Media keys, secure input and combinations intercepted by macOS can prevent detection.

## ChatGPT Desktop

ClickKeys reads the desktop number preset and supported single-combination overrides on refresh and when ChatGPT comes forward. The following are starting values. Custom bindings take precedence.

| Action | Typical keys | Click target |
|---|---|---|
| Go to chat 1–9 | ⌃1 to ⌃9 | Numbered conversations in sidebar order |
| Open My Dot | ⌘. | Personal Dot button, including the unnamed launcher |
| Show or hide tabs | ⇧⌘B | Tabs control at top right |
| Back or forward | ⌘[ or ⌘] | Navigation arrows |
| Focus tab 1–9 | ⌘1 to ⌘9 | Library and keyboard confirmations |
| Go to recent chat 1–6 | ⌥⌘1 to ⌥⌘6 | Library and keyboard confirmations |

**Settings… → ChatGPT Desktop → Automatic** follows the app’s chat and tab preset. The Control and Command choices override ClickKeys’ interpretation only. Hold the chat modifier in ChatGPT to check the displayed numbers. Pinned conversations and collapsed groups can affect them. Scrolling does not restart the count. Pin and archive buttons are excluded.

The sidebar matcher uses row structure and position. It does not need conversation titles or messages. A future app update may change this structure.

## Personal configuration

Add your own apps, aliases, fallback shortcuts and Dot names in a local JSON file. **Show Configuration Folder…** in the menu bar opens the location. The app works without this file. See the [configuration guide](Configuration.md) and [fictional example](Examples/config.example.json).

## Coverage and limitations

The [starter inventory](Resources/Shortcuts.tsv) contains **753 shortcuts for 10 apps**. It includes 699 menu entries and 54 additional defaults. Live totals change as apps, menus and local profiles change.

| App | Entries | App | Entries |
|---|---:|---|---:|
| Finder | 111 | Google Chrome | 85 |
| Terminal | 104 | ChatGPT | 75 |
| Microsoft Outlook | 102 | Claude | 64 |
| Preview | 97 | Microsoft Teams | 46 |
| Tailscale | 36 | Karabiner-Elements | 33 |

ClickKeys reads menus of regular running apps, including apps outside this table. A successful scan replaces the app’s reference menu and keeps unmatched defaults. Scans run off the UI thread with a 45-second cooldown on activation. The matcher also uses accessible button labels, standard toolbar aliases, shortcut annotations and explicit control metadata.

Custom-drawn controls, unusual layouts, localized menus, disabled commands and ambiguous labels can have gaps. Browser page controls need explicit shortcut metadata. A command may require a particular selection, window or mode. Defaults draw on the apps’ menus and shortcut definitions, [Chrome](https://support.google.com/chrome/answer/157179), [Teams](https://support.microsoft.com/en-us/accessibility/teams/keyboard-shortcuts-for-microsoft-teams) and [Outlook](https://support.microsoft.com/en-us/accessibility/outlook/mac/keyboard-shortcuts-in-outlook-for-mac).

## Privacy

- Accessibility is a broad macOS permission. ClickKeys reads menus and control metadata. The click listener pairs a left-button press with its release and keeps a transient hash of the most recent click hint to limit repeats.
- When confirmations are enabled, a passive listener is attached only to an eligible foreground process. It checks modifiers, key codes and the repeat flag against the cached shortcuts. It never requests typed characters, consumes keys or sends input.
- Click hints skip secure fields. Keyboard confirmations skip macOS secure input. Known password managers and selected system processes are excluded. Mute other apps as needed.
- There is no saved input or hint history. ClickKeys does not take screenshots, read the clipboard or request text field values. The live library stays in memory. Preferences include muted bundle identifiers and hashes of selected library commands.
- For ChatGPT support, ClickKeys reads the local desktop setting `primary-number-shortcut-target` in `~/.codex/config.toml` and shortcut overrides in `~/.codex/keybindings.json`. It never writes to those files. Pausing or muting ChatGPT stops these checks.

To uninstall, disable opening at login, quit ClickKeys, remove its Accessibility entry and move the app to the Trash. Your optional configuration is separate and can be kept for a later installation.

## Development

Run `swift test` or `swift test -c release`. Use `./build-app.sh` for the current Mac or `./build-app.sh --universal` for both architectures. The script writes to `.build/` or `CLICKKEYS_BUILD_DIR`. Set `CLICKKEYS_SIGN_IDENTITY` to sign with your own identity. Building does not alter the installed app.

Run `./Scripts/package-release.sh` to produce a universal ZIP and a SHA-256 checksum. This script verifies the signature and rejects unexpected files in the bundle before packaging.

- [KeyCore](Sources/KeyCore) contains the shortcut parser, library, click matching, keyboard lookup and configuration validation.
- [ClickKeys](Sources/ClickKeys) contains the AppKit interface, passive listeners and Accessibility readers.
- [Tests](Tests/KeyCoreTests) use synthetic controls and local fixtures. They don’t require an Accessibility grant.
