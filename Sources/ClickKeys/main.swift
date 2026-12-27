import AppKit
import KeyCore

// Validate files without launching AppKit, scanning other apps, requesting
// Accessibility, or printing the configured names and shortcuts.
if CommandLine.arguments.dropFirst().first == "--check-config" {
    let args = CommandLine.arguments
    guard args.count <= 3 else {
        FileHandle.standardError.write(Data("Usage: ClickKeys --check-config [path]\n".utf8))
        exit(2)
    }
    let url = args.count == 3 ? URL(fileURLWithPath:args[2]) : LocalConfiguration.location
    do {
        let config = try LocalConfiguration.load(from:url, optional:false)
        let commands = config.profiles.values.reduce(0) { $0 + $1.commands.count }
        func quantity(_ n: Int, _ name: String) -> String { "\(n) \(name)" + (n == 1 ? "" : "s") }
        print(["Valid configuration", quantity(config.profiles.count,"app"),
               quantity(commands,"shortcut"), quantity(config.dotNames.count,"Dot name")].joined(separator:" · "))
        exit(0)
    } catch {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
