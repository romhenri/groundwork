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
        // The venv name is what pipx commands take (it includes any --suffix), so it names the row.
        try JSONDecoder().decode(List.self, from: data).venvs.map { venv, info in
            Package(name: venv, kind: .pipx, summary: "", installedVersion: info.metadata.main_package.package_version)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private struct List: Decodable {
        struct Venv: Decodable {
            struct Metadata: Decodable {
                struct Main: Decodable { let package_version: String }
                let main_package: Main
            }
            let metadata: Metadata
        }
        let venvs: [String: Venv]
    }
}

/// Per-manager actions and loading for the Packages table.
public enum Packages {
    public static func upgrade(_ p: Package) -> Action {
        switch p.kind {
        case .formula, .cask: Brew.upgrade(p)
        case .npm: updated(p.name, Command("npm", "install", "-g", "\(p.name)@latest"))
        case .pipx: updated(p.name, Command("pipx", "upgrade", p.name))
        }
    }

    public static func uninstall(_ p: Package) -> Action {
        switch p.kind {
        case .formula, .cask: Brew.uninstall(p)
        case .npm: Brew.uninstall(p, command: Command("npm", "uninstall", "-g", p.name))
        case .pipx: Brew.uninstall(p, command: Command("pipx", "uninstall", p.name))
        }
    }

    /// Install with a manager; brew works out by itself whether the name is a formula or a cask.
    public static func install(_ name: String, with kind: Package.Kind) -> Action {
        switch kind {
        case .formula, .cask: Brew.install(name)
        case .npm: installed(name, Command("npm", "install", "-g", name))
        case .pipx: installed(name, Command("pipx", "install", name))
        }
    }

    /// Homebrew must load; npm and pipx are optional, so each failure is reported without hiding the rest.
    @MainActor
    public static func loadAll(console: Console, npm: Bool, pipx: Bool) async throws -> (packages: [Package], problems: [String]) {
        var packages = try await Brew.loadPackages(console: console)
        var problems: [String] = []
        if npm {
            do { packages += try await Npm.loadPackages(console: console) } catch { problems.append("npm: \(error)") }
        }
        if pipx {
            do { packages += try await Pipx.loadPackages(console: console) } catch { problems.append("pipx: \(error)") }
        }
        return (packages.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }, problems)
    }

    private static func updated(_ name: String, _ command: Command) -> Action {
        Action(title: String(localized: "Upgrade \(name)"), command: command) { _, d in String(localized: "\(name) updated in \(formatDuration(d)).") }
    }

    private static func installed(_ name: String, _ command: Command) -> Action {
        Action(title: String(localized: "Install \(name)"), command: command) { _, d in String(localized: "\(name) installed in \(formatDuration(d)).") }
    }
}

func isBlank(_ data: Data) -> Bool { !data.contains { !Character(UnicodeScalar($0)).isWhitespace } }
