# Personal configuration

ClickKeys works with its built-in shortcuts and live menu scans. An optional JSON file adds local apps, fallback commands, accessible control names and personal Dot labels.

## Set up your file

1. Choose **Show Configuration Folder…** from the ClickKeys menu bar icon. The folder is `~/Library/Application Support/ClickKeys/`.
2. Save a plain UTF-8 file named `config.json` there. Use the [example](Examples/config.example.json) as a template. Replace the fictional bundle identifiers and labels. If you already have a file, merge the new entries into it.
3. Quit and reopen ClickKeys to load the changes. Search the library for the app or shortcut. **Refresh Shortcuts** updates live menus and ChatGPT preferences. Local JSON loads at launch.

The configuration belongs to your macOS account. It lives outside the app and repository, so replacing the app leaves the file alone. No signing or rebuilding is needed for edits. The build script copies only the built-in shortcut inventory, icon and app metadata into the app alongside the executable.

### Minimal example

```json
{
  "version": 1,
  "profiles": [
    {
      "apps": { "org.example.canvas": "Example Canvas" },
      "aliases": { "Add board": "New Board" },
      "shortcuts": [
        { "title": "New Board", "menu": "File", "keys": "Cmd+N" }
      ]
    }
  ]
}
```

A button labeled **Add board** can now resolve to **New Board** and show **⌘N**. A live menu command with that title takes precedence. These settings teach shortcuts the app already supports. They cannot assign a new shortcut to another app.

Find an app’s bundle identifier with the following command, substituting its actual path.

```sh
plutil -extract CFBundleIdentifier raw "/Applications/Example Canvas.app/Contents/Info.plist"
```

## Reference

| Root key | Purpose |
|---|---|
| `version` | Required. Use the number `1`. |
| `profiles` | Optional list of groups of apps and matching rules. |
| `dotNames` | Optional list of names for ChatGPT’s personal Dot. The first name also appears in the library. For example, `["Nimbus"]` recognizes that label in the sidebar. Conversation rows are excluded. |

A profile has the following fields.

| Key | Purpose |
|---|---|
| `apps` | Required map of macOS bundle IDs to display names. Group stable and preview builds here to reuse the same rules. Each keeps an independent inventory and mute setting. |
| `shortcuts` | An array of commands. Each needs a `title` and `keys`. `menu` defaults to `Custom`. The token `{app}` expands to the display name in titles and menus. |
| `aliases` | Map a normalized button label to a command title. Labels are matched without case or a trailing ellipsis. |
| `linkLabels` | Allow only listed link labels to use menu matching in this app. Browser page links still need explicit shortcut metadata. |
| `searchFields` | Allow listed search field labels to match a command or alias. ClickKeys does not read the field’s value. |
| `retryControls` | Set to `true` for apps that populate accessibility information late. A bounded recheck runs during or just after a click. |

### Shortcut precedence

- Use `"source": "menu"` for a reference menu command that a successful scan should replace.
- Use `"source": "default"` or omit `source` for an extra action absent from menus. A live command with the same normalized title still wins.
- A configured command replaces a bundled entry with the same normalized title in that app. Multiple configured variants can share a title.
- Write a single combination such as `Cmd+Shift+N`, `⌃1`, `Option+Return` or `F6`. A sequence such as `Cmd+K Cmd+P` is unsupported. Plain text and Shift-only typing cannot trigger keyboard confirmations.
- A local profile cannot override the app exclusions for sensitive processes. Use **Mute** for any other app you want to ignore.

## Validate without running the menu bar app

```sh
/Applications/ClickKeys.app/Contents/MacOS/ClickKeys --check-config
```

To check another file, supply its path. From a source checkout, run the following command.

```sh
swift run ClickKeys --check-config Examples/config.example.json
```

The validator prints counts without printing your aliases or shortcuts. It exits with zero for a valid file and a nonzero status for errors. It works without Accessibility access.

Use a regular file of at most 512 KB. Symbolic links are rejected. The limits are 128 app identifiers, 5,000 expanded shortcuts and 16 Dot names. List each bundle ID once. A missing optional file is normal. If a supplied configuration is invalid, ClickKeys uses its built-in library and reports the problem in the library window. Fix the file and relaunch.

Keep personal files outside version control. `config.json`, `*.private.json` and `*.local.json` are ignored by this project. The checked-in example uses fictional data.
