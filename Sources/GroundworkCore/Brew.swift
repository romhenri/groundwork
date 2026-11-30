import Foundation

/// Homebrew adapter: the commands Groundwork runs and how their output is read.
public enum Brew {
    /// `brew cleanup`, previewed with `--dry-run`.
    public static let cleanup = Action(
        title: String(localized: "Clean up Homebrew"),
        command: Command("brew", "cleanup"),
        preview: PreviewStep(command: Command("brew", "cleanup", "--dry-run")) { out in
            let items = out.stdout.split(separator: "\n").compactMap(cleanupItem)
            let total = approximate(in: out.stdout, verb: "would free")
            let size = total.map { " (\($0))" } ?? ""
            return Preview(items: items, message: items.count == 1
                ? String(localized: "This removes 1 item\(size) from Homebrew. Run?")
                : String(localized: "This removes \(items.count) items\(size) from Homebrew. Run?"))
        },
        summarize: { out, duration in
            if let freed = approximate(in: out.stdout, verb: "has freed") { return String(localized: "\(freed) freed in \(formatDuration(duration)).") }
            return String(localized: "Homebrew cleanup finished in \(formatDuration(duration)).")
        }
    )

    /// "Would remove: /path (12.3MB)" -> "/path (12.3MB)"; "Would remove (broken link): /path" -> "/path (broken link)".
    static func cleanupItem(_ line: Substring) -> String? {
        guard line.hasPrefix("Would remove") else { return nil }
        if line.hasPrefix("Would remove: ") { return String(line.dropFirst("Would remove: ".count)) }
        guard let open = line.firstIndex(of: "("), let close = line.firstIndex(of: ")"), open < close,
              let colon = line[close...].firstIndex(of: ":") else { return nil }
        let reason = line[line.index(after: open)..<close]
        return line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces) + " (\(reason))"
    }

    /// Reads "... would free approximately 221.4MB of disk space." as "221.4 MB".
    static func approximate(in text: String, verb: String) -> String? { approximateRaw(in: text, verb: verb).map { spaced($0) } }

    /// The size token as brew printed it, e.g. "221.4MB".
    static func approximateRaw(in text: String, verb: String) -> String? {
        guard let r = text.range(of: "\(verb) approximately ") else { return nil }
        return String(text[r.upperBound...].prefix { !$0.isWhitespace })
    }
}

/// "0.4 s" under ten seconds, "14 s" above; the decimal separator follows the UI language.
public func formatDuration(_ seconds: TimeInterval, locale: Locale = uiLocale) -> String {
    "\(seconds.formatted(.number.precision(.fractionLength(seconds < 10 ? 1 : 0)).grouping(.never).locale(locale))) s"
}

/// Locale of the language the UI is shown in (English or Portuguese), not the region: numbers in a sentence
/// must match the sentence's language.
public var uiLocale: Locale { Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en") }

public struct Package: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case formula, cask, npm, pipx
        public var isBrew: Bool { self == .formula || self == .cask }
        /// Shown in the Kind column (localized by the app).
        public var label: String {
            switch self {
            case .formula: "Formula"
            case .cask: "Cask"
            case .npm: "npm"
            case .pipx: "pipx"
            }
        }
    }

    public let name: String
    public let kind: Kind
    public let summary: String
    public let installedVersion: String
    /// Set when `brew outdated` lists a newer version.
    public let latestVersion: String?
    public let pinned: Bool

    public init(name: String, kind: Kind, summary: String, installedVersion: String, latestVersion: String? = nil, pinned: Bool = false) {
        self.name = name
        self.kind = kind
        self.summary = summary
        self.installedVersion = installedVersion
        self.latestVersion = latestVersion
        self.pinned = pinned
    }

    public var id: String { "\(kind.rawValue):\(name)" }
    public var isOutdated: Bool { latestVersion != nil }
    /// `--cask` for casks, nothing for formulae.
    var kindFlag: [String] { kind == .cask ? ["--cask"] : [] }
}

extension Brew {
    public static let infoInstalled = Command("brew", "info", "--json=v2", "--installed")
    public static let outdatedCommand = Command("brew", "outdated", "--json=v2")

    /// Installed formulae and casks, with outdated ones carrying their newer version, sorted by name.
    @MainActor
    public static func loadPackages(console: Console) async throws -> [Package] {
        async let installed = console.query(infoInstalled)
        async let outdated = console.query(outdatedCommand)
        return try await parsePackages(installed: installed, outdated: outdated)
    }

    public static func parsePackages(installed: Data, outdated: Data) throws -> [Package] {
        let info = try JSONDecoder().decode(Info.self, from: installed)
        let old = try JSONDecoder().decode(Outdated.self, from: outdated)
        let newer = Dictionary(old.formulae.map { ("formula:\($0.name)", $0) } + old.casks.map { ("cask:\($0.name)", $0) },
                               uniquingKeysWith: { a, _ in a })
        let formulae = info.formulae.map { f in
            let o = newer["formula:\(f.name)"]
            return Package(name: f.name, kind: .formula, summary: f.desc ?? "",
                           installedVersion: f.installed.last?.version ?? f.versions.stable ?? "",
                           latestVersion: o?.current_version, pinned: f.pinned)
        }
        let casks = info.casks.map { c in
            let o = newer["cask:\(c.token)"]
            return Package(name: c.token, kind: .cask, summary: c.desc ?? "",
                           installedVersion: o?.installed_versions.first ?? c.installed ?? c.version,
                           latestVersion: o?.current_version, pinned: o?.pinned ?? false)
        }
        return (formulae + casks).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Size in bytes of Homebrew's download cache.
    @MainActor
    public static func cacheSize(console: Console) async throws -> Int64 {
        let out = try await console.run(Command("brew", "--cache"))
        let path = out.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return await Task.detached { directorySize(URL(fileURLWithPath: path)) }.value
    }

    public static func upgrade(_ p: Package) -> Action {
        Action(title: String(localized: "Upgrade \(p.name)"), command: Command("brew", ["upgrade"] + p.kindFlag + [p.name])) { _, d in
            String(localized: "\(p.name) updated in \(formatDuration(d)).")
        }
    }

    public static func upgradeAll(count: Int) -> Action {
        Action(title: String(localized: "Upgrade all packages"), command: Command("brew", "upgrade")) { _, d in
            count == 1 ? String(localized: "1 package updated in \(formatDuration(d)).")
                : String(localized: "\(count) packages updated in \(formatDuration(d)).")
        }
    }

    public static func install(_ name: String) -> Action {
        Action(title: String(localized: "Install \(name)"), command: Command("brew", "install", name)) { _, d in
            String(localized: "\(name) installed in \(formatDuration(d)).")
        }
    }

    /// Destructive: no dry-run exists, so the preview names exactly what goes.
    /// `command` lets npm and pipx rows share the same preview and copy.
    public static func uninstall(_ p: Package, command: Command? = nil) -> Action {
        let label = "\(p.name) \(p.installedVersion)"
        return Action(title: String(localized: "Uninstall \(p.name)"), command: command ?? Command("brew", ["uninstall"] + p.kindFlag + [p.name]),
                      preview: PreviewStep(command: nil) { _ in Preview(items: [label], message: String(localized: "This uninstalls \(label). Run?")) },
                      summarize: { _, _ in String(localized: "\(p.name) uninstalled.") })
    }

    // Only the fields Groundwork reads from brew's JSON v2.
    private struct Info: Decodable {
        struct Formula: Decodable {
            struct Versions: Decodable { let stable: String? }
            struct Installed: Decodable { let version: String }
            let name: String
            let desc: String?
            let pinned: Bool
            let versions: Versions
            let installed: [Installed]
        }
        struct Cask: Decodable {
            let token: String
            let desc: String?
            let version: String
            let installed: String?
        }
        let formulae: [Formula]
        let casks: [Cask]
    }

    private struct Outdated: Decodable {
        struct Entry: Decodable {
            let name: String
            let installed_versions: [String]
            let current_version: String
            let pinned: Bool
        }
        let formulae: [Entry]
        let casks: [Entry]
    }
}

/// Total allocated size of a directory tree; 0 if it does not exist.
public func directorySize(_ url: URL) -> Int64 {
    let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
    guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return 0 }
    var total: Int64 = 0
    for case let file as URL in e {
        guard let v = try? file.resourceValues(forKeys: keys), v.isRegularFile == true else { continue }
        total += Int64(v.totalFileAllocatedSize ?? 0)
    }
    return total
}
