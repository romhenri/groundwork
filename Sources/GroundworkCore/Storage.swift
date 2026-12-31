import Foundation

/// What a cleanup would free, measured before running it.
public struct Estimate: Sendable, Equatable {
    public let bytes: Int64
    public let items: [String]
    /// Confirmation copy shown when running after this estimate.
    public let message: String

    public init(bytes: Int64, items: [String], message: String) {
        self.bytes = bytes
        self.items = items
        self.message = message
    }

    public var isEmpty: Bool { bytes == 0 && items.isEmpty }
}

extension Action {
    /// The same action, confirmed with an estimate the user has already seen, so the dry-run doesn't run twice.
    public func confirming(_ estimate: Estimate) -> Action {
        Action(title: title, command: command,
               preview: PreviewStep(command: nil) { _ in Preview(items: estimate.items, message: estimate.message) },
               summarize: summarize)
    }
}

/// One of Mole's storage commands, with its dry-run as the estimate.
public struct MoleTask: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let explanation: String
    /// nil when Mole has no non-interactive dry-run (its picker is the preview), so there is nothing to estimate.
    public let dryRun: Command?
    /// nil when Mole can only do it interactively; then `terminalCommand` is offered instead.
    public let action: Action?
    public let terminalCommand: Command?
    let parse: @Sendable (String) -> Estimate

    @MainActor
    public func estimate(_ console: Console) async throws -> Estimate {
        guard let dryRun else { return Estimate(bytes: 0, items: [], message: "") }
        let out = try await console.run(dryRun)
        guard let code = out.exitCode else { throw CancellationError() }
        guard code == 0 else { throw CLIError.failed(String(localized: "`\(dryRun.display)` exited with code \(String(code))")) }
        return parse(out.stdout)
    }

    public static let clean = MoleTask(
        id: "clean", title: String(localized: "Caches, logs and leftovers"),
        explanation: String(localized: "User caches, app and browser caches, developer tool caches, logs, and leftovers of apps you already removed."),
        dryRun: Command("mo", "clean", "--dry-run"), action: Mole.clean, terminalCommand: nil
    ) { text in
        let preview = Mole.clean.preview!.build(Collected(stdout: text, exitCode: 0))
        return Estimate(bytes: total(#"Potential space: ([0-9.]+[KMGT]?B)"#, text), items: preview.items, message: preview.message)
    }

    public static let purge = MoleTask(
        id: "purge", title: String(localized: "Project build artifacts"),
        explanation: String(localized: "node_modules, .venv, .next, build folders and similar in your project folders. They come back with the next install or build."),
        dryRun: Command("mo", "purge", "--dry-run"), action: Mole.purge, terminalCommand: nil
    ) { text in
        let preview = Mole.purge.preview!.build(Collected(stdout: text, exitCode: 0))
        return Estimate(bytes: total(#"Would free approximately: ([0-9.]+[KMGT]?B)"#, text), items: preview.items, message: preview.message)
    }

    public static let installer = MoleTask(
        id: "installer", title: String(localized: "Installer files"),
        explanation: String(localized: ".dmg, .pkg, .zip and other installers left in Downloads and elsewhere. Mole asks which ones to remove, so it runs in Terminal."),
        dryRun: Command("mo", "installer", "--dry-run"), action: nil, terminalCommand: Command("mo", "installer")
    ) { text in
        let summary = Mole.installerSummary(text)
        return Estimate(bytes: total(#"free ([0-9.]+[KMGT]?B)"#, text), items: summary.map { [$0] } ?? [], message: summary ?? "")
    }

    public static let slim = MoleTask(
        id: "slim", title: String(localized: "Intel code in universal apps"),
        explanation: String(localized: "Removes the Intel half of apps that ship for both chips. Originals go to the Trash and app updates bring it back. Mole asks which apps, so it runs in Terminal."),
        dryRun: Command("mo", "slim", "--dry-run"), action: nil, terminalCommand: Command("mo", "slim")
    ) { text in
        // "  Google Chrome            586.4MB" lines, then "3 apps, 677.3MB of Intel code".
        let items = text.split(separator: "\n").compactMap { line -> String? in
            guard line.hasPrefix("  "), let m = firstMatch(#"^\s+(.+?)\s{2,}([0-9.]+[KMGT]?B)$"#, in: String(line)) else { return nil }
            return "\(m[0]) · \(m[1])"
        }
        let summary = text.split(separator: "\n").first { $0.contains("of Intel code") }.map(String.init)
        return Estimate(bytes: total(#", ([0-9.]+[KMGT]?B) of Intel code"#, text), items: items, message: summary ?? "")
    }

    public static let uninstall = MoleTask(
        id: "uninstall", title: String(localized: "Apps you no longer use"),
        explanation: String(localized: "Removes apps together with their caches, preferences and support files. Mole lists your apps with size and last use, and you pick which go, so it runs in Terminal."),
        dryRun: nil, action: nil, terminalCommand: Command("mo", "uninstall")
    ) { _ in Estimate(bytes: 0, items: [], message: "") }

    public static let all = [clean, purge, installer, slim, uninstall]

    private static func total(_ pattern: String, _ text: String) -> Int64 {
        firstMatch(pattern, in: text).map { parseSize($0[0]) } ?? 0
    }
}

/// A specific cache or store, cleaned with its own tool's command.
public struct CleanupTarget: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let detail: String
    /// The executable that must be installed for this target to be offered.
    public let tool: String
    public let command: Command
    let measure: @MainActor @Sendable (Console) async throws -> Estimate

    @MainActor
    public func estimate(_ console: Console) async throws -> Estimate { try await measure(console) }

    /// Destructive: confirmed with the estimate the user just saw.
    public func action(_ estimate: Estimate) -> Action {
        let name = name
        return Action(title: String(localized: "Clean \(name)"), command: command,
                      preview: PreviewStep(command: nil) { _ in Preview(items: estimate.items, message: estimate.message) },
                      summarize: { _, d in String(localized: "\(name) cleaned in \(formatDuration(d)).") })
    }

    public static func available(runner: any CLIRunner) -> [CleanupTarget] {
        all.filter { runner.locate($0.tool) != nil }
    }

    public static let all: [CleanupTarget] = [
        CleanupTarget(id: "brew", name: String(localized: "Homebrew downloads"),
                      detail: String(localized: "Every cached download and old version, not just the outdated ones."),
                      tool: "brew", command: Command("brew", "cleanup", "--prune=all")) { console in
            let dryRun = Command("brew", "cleanup", "--prune=all", "--dry-run")
            let out = try await console.run(dryRun)
            let items = out.stdout.split(separator: "\n").compactMap(Brew.cleanupItem)
            let bytes = Brew.approximateRaw(in: out.stdout, verb: "would free").map(parseSize) ?? 0
            return Estimate(bytes: bytes, items: items, message: confirmation(bytes, String(localized: "Homebrew downloads")))
        },
        folder("npm", String(localized: "npm cache"), String(localized: "Downloaded packages npm keeps for reuse."),
               tool: "npm", Command("npm", "cache", "clean", "--force"), path: Command("npm", "config", "get", "cache"), sub: "_cacache"),
        folder("pip", String(localized: "pip cache"), String(localized: "Wheels and downloads pip keeps for reuse."),
               tool: "pip3", Command("pip3", "cache", "purge"), path: Command("pip3", "cache", "dir")),
        folder("uv", String(localized: "uv cache"), String(localized: "Packages and Python builds uv keeps for reuse."),
               tool: "uv", Command("uv", "cache", "clean"), path: Command("uv", "cache", "dir")),
        folder("pnpm", String(localized: "pnpm store"),
               String(localized: "Only packages no project uses are removed, so less than the estimate may be freed."),
               tool: "pnpm", Command("pnpm", "store", "prune"), path: Command("pnpm", "store", "path")),
        folder("yarn", String(localized: "Yarn cache"), String(localized: "Downloaded packages Yarn keeps for reuse."),
               tool: "yarn", Command("yarn", "cache", "clean"), path: Command("yarn", "cache", "dir")),
        CleanupTarget(id: "docker", name: String(localized: "Docker"),
                      detail: String(localized: "Stopped containers, unused networks, dangling images and build cache. Docker must be running."),
                      tool: "docker", command: Command("docker", "system", "prune", "-f")) { console in
            do {
                let df = try await console.query(Command("docker", "system", "df", "--format", "{{json .}}"))
                return parseDockerDF(String(decoding: df, as: UTF8.self))
            } catch CLIError.failed(let message) where message.contains("Cannot connect to the Docker daemon") {
                throw CLIError.failed(String(localized: "Docker is not running. Start Docker Desktop or OrbStack, then estimate again."))
            }
        },
    ]

    /// Sums the "Reclaimable" column of `docker system df --format '{{json .}}'`.
    public static func parseDockerDF(_ text: String) -> Estimate {
        struct Row: Decodable { let `Type`: String; let Reclaimable: String }
        var bytes: Int64 = 0
        var items: [String] = []
        for line in text.split(separator: "\n") {
            guard let row = try? JSONDecoder().decode(Row.self, from: Data(line.utf8)) else { continue }
            let size = String(row.Reclaimable.split(separator: " ").first ?? "0B")
            let b = parseSize(size)
            if b > 0 { bytes += b; items.append("\(row.Type): \(size)") }
        }
        return Estimate(bytes: bytes, items: items, message: confirmation(bytes, String(localized: "Docker")))
    }

    /// A cache whose size is the folder the tool reports.
    private static func folder(_ id: String, _ name: String, _ detail: String, tool: String, _ command: Command,
                               path: Command, sub: String? = nil) -> CleanupTarget {
        CleanupTarget(id: id, name: name, detail: detail, tool: tool, command: command) { console in
            let out = try await console.run(path)
            guard out.exitCode == 0 else { throw CLIError.failed(String(localized: "`\(path.display)` exited with code \(String(out.exitCode ?? -1))")) }
            var url = URL(fileURLWithPath: out.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
            if let sub { url.appendPathComponent(sub) }
            let bytes = await Task.detached { [url] in directorySize(url) }.value
            return Estimate(bytes: bytes, items: bytes > 0 ? [url.path] : [], message: confirmation(bytes, name))
        }
    }

    private static func confirmation(_ bytes: Int64, _ name: String) -> String {
        String(localized: "This frees about \(formatBytes(bytes)) from \(name). Run?")
    }
}
