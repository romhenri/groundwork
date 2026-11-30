import Foundation

/// Global npm packages.
public enum Npm {
    public static let listCommand = Command("npm", "ls", "-g", "--depth=0", "--json")
    public static let outdatedCommand = Command("npm", "outdated", "-g", "--json")

    @MainActor
    public static func loadPackages(console: Console) async throws -> [Package] {
        let list = try await console.query(listCommand)
        // `npm outdated` exits 1 whenever something is outdated, so 1 is a normal answer here.
        let out = try await console.run(outdatedCommand, quiet: true)
        guard let code = out.exitCode else { throw CancellationError() }
        guard code <= 1 else { throw CLIError.failed(String(localized: "`\(outdatedCommand.display)` exited with code \(String(code))")) }
        return try parsePackages(list: list, outdated: Data(out.stdout.utf8))
    }

    public static func parsePackages(list: Data, outdated: Data) throws -> [Package] {
        let installed = try JSONDecoder().decode(List.self, from: list).dependencies ?? [:]
        let newer = isBlank(outdated) ? [:] : try JSONDecoder().decode([String: Outdated].self, from: outdated)
        return installed.map { name, dep in
            Package(name: name, kind: .npm, summary: "", installedVersion: dep.version ?? "", latestVersion: newer[name]?.latest)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public static func updateAll(count: Int) -> Action {
        Action(title: String(localized: "Update all npm packages"), command: Command("npm", "update", "-g")) { _, d in
            count == 1 ? String(localized: "1 package updated in \(formatDuration(d)).")
                : String(localized: "\(count) packages updated in \(formatDuration(d)).")
        }
    }

    private struct List: Decodable {
        struct Dependency: Decodable { let version: String? }
        let dependencies: [String: Dependency]?
    }
    private struct Outdated: Decodable { let latest: String? }
}

/// Python apps installed with pipx. pipx has no machine-readable outdated list, so versions only.
public enum Pipx {
    public static let listCommand = Command("pipx", "list", "--json")
    public static let upgradeAll = Action(title: String(localized: "Upgrade all pipx apps"), command: Command("pipx", "upgrade-all")) { _, d in
        String(localized: "pipx apps upgraded in \(formatDuration(d)).")
    }

    @MainActor
    public static func loadPackages(console: Console) async throws -> [Package] {
        try parsePackages(try await console.query(listCommand))
    }

    public static func parsePackages(_ data: Data) throws -> [Package] {
        try JSONDecoder().decode(List.self, from: data).venvs.values.map {
            let main = $0.metadata.main_package
            return Package(name: main.package, kind: .pipx, summary: "", installedVersion: main.package_version)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private struct List: Decodable {
        struct Venv: Decodable {
            struct Metadata: Decodable {
                struct Main: Decodable { let package: String; let package_version: String }
                let main_package: Main
            }
            let metadata: Metadata
        }
        let venvs: [String: Venv]
    }
}

/// Per-manager actions for a row of the Packages table.
public enum Packages {
    public static func upgrade(_ p: Package) -> Action {
        switch p.kind {
        case .formula, .cask: return Brew.upgrade(p)
        case .npm:
            return Action(title: String(localized: "Upgrade \(p.name)"), command: Command("npm", "install", "-g", "\(p.name)@latest")) { _, d in
                String(localized: "\(p.name) updated in \(formatDuration(d)).")
            }
        case .pipx:
            return Action(title: String(localized: "Upgrade \(p.name)"), command: Command("pipx", "upgrade", p.name)) { _, d in
                String(localized: "\(p.name) updated in \(formatDuration(d)).")
            }
        }
    }

    /// Destructive: the preview names exactly what goes.
    public static func uninstall(_ p: Package) -> Action {
        let command = switch p.kind {
        case .formula, .cask: Brew.uninstall(p).command
        case .npm: Command("npm", "uninstall", "-g", p.name)
        case .pipx: Command("pipx", "uninstall", p.name)
        }
        let label = "\(p.name) \(p.installedVersion)"
        return Action(title: String(localized: "Uninstall \(p.name)"), command: command,
                      preview: PreviewStep(command: nil) { _ in Preview(items: [label], message: String(localized: "This uninstalls \(label). Run?")) },
                      summarize: { _, _ in String(localized: "\(p.name) uninstalled.") })
    }
}

func isBlank(_ data: Data) -> Bool { !data.contains { !Character(UnicodeScalar($0)).isWhitespace } }
