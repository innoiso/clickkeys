import Foundation

/// Optional, data-only rules. No app names or mappings from a user's file
/// are copied into the bundle, the repository, or a saved menu scan.
public struct LocalConfiguration: Sendable {
    public struct Profile: Sendable {
        public let name: String
        public let commands: [Command]
        public let aliases: [String: String]
        public let linkLabels: Set<String>
        public let searchFields: Set<String>
    }

    private struct Document: Decodable {
        let version: Int
        let dotNames: [String]?
        let profiles: [Group]?
    }
    private struct Group: Decodable {
        let apps: [String: String]
        let shortcuts: [Entry]?
        let aliases: [String: String]?
        let linkLabels: [String]?
        let searchFields: [String]?
        let retryControls: Bool?
    }
    private struct Entry: Decodable {
        enum Source: String, Decodable { case menu, `default` }
        let title: String
        let menu: String?
        let keys: String
        let source: Source?
    }
    public struct Problem: LocalizedError {
        let message: String
        public var errorDescription: String? { message }
        init(_ message: String) { self.message = message }
    }

    public static var location: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClickKeys", isDirectory: true)
            .appendingPathComponent("config.json")
    }
    private static let maxSize = 512 * 1024
    public private(set) var profiles: [String: Profile] = [:]
    public private(set) var dotNames: [String] = []
    public private(set) var delayedControls: Set<String> = [ChatGPTBindings.bundleID]
    public init() {}

    /// Load once at startup. Missing configuration is normal on a fresh Mac.
    /// Explicit validation requests should report a missing file instead.
    public static func load(from url: URL = location, optional: Bool = true) throws -> Self {
        do {
            let properties = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard properties.isRegularFile == true, properties.isSymbolicLink != true,
                  (properties.fileSize ?? Int.max) <= maxSize else {
                throw Problem("Use a regular config.json file of 512 KB or less.")
            }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            return try Self(data: handle.read(upToCount: maxSize + 1) ?? Data())
        } catch let error as CocoaError where optional && error.code == .fileReadNoSuchFile {
            return Self()
        } catch let problem as Problem { throw problem }
        catch { throw Problem("ClickKeys could not read the configuration file.") }
    }

    public init(data: Data) throws {
        guard data.count <= Self.maxSize else { throw Problem("Configuration exceeds 512 KB.") }
        let document: Document
        do {
            document = try JSONDecoder().decode(Document.self, from: data)
        } catch let DecodingError.typeMismatch(_, context) {
            throw Problem("Incorrect value type at \(Self.path(context.codingPath)).")
        } catch let DecodingError.keyNotFound(key, context) {
            throw Problem("Missing \(key.stringValue) at \(Self.path(context.codingPath)).")
        } catch {
            throw Problem("Check the JSON syntax and shortcut source values in config.json.")
        }
        guard document.version == 1 else { throw Problem("Use configuration version 1.") }
        try Self.checkFields(data)
        dotNames = try (document.dotNames ?? []).map { try Self.label($0) }
        guard dotNames.count <= 16 else { throw Problem("Use at most 16 Dot names.") }

        var total = 0
        for (offset, group) in (document.profiles ?? []).enumerated() {
            let number = offset + 1
            guard !group.apps.isEmpty, profiles.count + group.apps.count <= 128 else {
                throw Problem("Profile \(number) needs at least one app. The file may define at most 128 apps.")
            }
            let entries = group.shortcuts ?? []
            total += group.apps.count * entries.count
            guard total <= 5000 else { throw Problem("Use at most 5,000 shortcuts across all apps.") }
            var aliases: [String: String] = [:]
            for (label, command) in group.aliases ?? [:] {
                let key = Text.normalized(try Self.label(label))
                guard aliases[key] == nil else { throw Problem("Repeated control alias in profile \(number).") }
                aliases[key] = try Self.label(command)
            }
            let links = try Set((group.linkLabels ?? []).map { Text.normalized(try Self.label($0)) })
            let fields = try Set((group.searchFields ?? []).map { Text.normalized(try Self.label($0)) })
            for (id, rawName) in group.apps {
                guard id.utf8.count <= 200, id.contains("."), !id.contains(".."),
                      id.range(of: #"^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$"#, options: .regularExpression) != nil,
                      !AppPolicy.isPrivate(id), profiles[id] == nil else {
                    throw Problem("Invalid, excluded or repeated app identifier in profile \(number).")
                }
                let name = try Self.label(rawName)
                let commands = try entries.enumerated().map { n, row -> Command in
                    let title = try Self.label(row.title.replacingOccurrences(of:"{app}",with:name))
                    let menu = try Self.label((row.menu ?? "Custom").replacingOccurrences(of:"{app}",with:name))
                    guard let keys = Shortcut.parse(row.keys, allowBareKey: true),
                          Text.commandTitle(title) == title else {
                        throw Problem("Check the title and keys of shortcut \(n + 1) in profile \(number).")
                    }
                    return Command(title, menu, keys, origin: row.source == .menu ? .bundled : .standard)
                }
                profiles[id] = Profile(name:name, commands:commands, aliases:aliases, linkLabels:links, searchFields:fields)
                if group.retryControls == true { delayedControls.insert(id) }
            }
        }
    }

    private static func label(_ input: String) throws -> String {
        let clean = input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !Text.normalized(clean).isEmpty, clean.count <= 100,
              clean.rangeOfCharacter(from:.controlCharacters) == nil else {
            throw Problem("Use short, nonempty, single-line labels in config.json.")
        }
        return clean
    }
    private static func path(_ keys: [CodingKey]) -> String {
        keys.isEmpty ? "the root" : keys.map(\.stringValue).joined(separator: ".")
    }

    // JSONDecoder normally ignores typos. Report them before applying any rules.
    private static func checkFields(_ data: Data) throws {
        guard let root = try JSONSerialization.jsonObject(with:data) as? [String:Any] else {
            throw Problem("Expected a JSON object.")
        }
        func check(_ object: [String:Any], _ allowed: Set<String>, _ whereFound: String) throws {
            guard Set(object.keys).isSubset(of:allowed) else {
                throw Problem("Unrecognized field in \(whereFound). Check the example configuration.")
            }
        }
        try check(root, ["version","dotNames","profiles"], "config.json")
        for (n, group) in (root["profiles"] as? [[String:Any]] ?? []).enumerated() {
            try check(group, ["apps","shortcuts","aliases","linkLabels","searchFields","retryControls"], "profile \(n + 1)")
            for (i, entry) in (group["shortcuts"] as? [[String:Any]] ?? []).enumerated() {
                try check(entry, ["title","menu","keys","source"], "shortcut \(i + 1) of profile \(n + 1)")
            }
        }
    }
}
