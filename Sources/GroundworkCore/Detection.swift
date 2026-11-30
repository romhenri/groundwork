public struct ToolStatus: Sendable, Equatable {
    public let name: String
    /// First non-empty line of `--version`, nil when the tool is not installed.
    public let version: String?
    public init(name: String, version: String?) {
        self.name = name
        self.version = version
    }
    public var installed: Bool { version != nil }
}

/// CLIs Groundwork looks for. brew and mo back whole modules; npm and pipx only add rows to Packages.
public let knownTools = ["brew", "mo", "npm", "pipx"]

/// Missing optional tools are normal, not a warning.
public func isOptionalTool(_ name: String) -> Bool { name == "npm" || name == "pipx" }

@MainActor
public func detectTools(console: Console, tools: [String] = knownTools) async -> [ToolStatus] {
    var result: [ToolStatus] = []
    for tool in tools {
        guard console.runner.locate(tool) != nil,
              let out = try? await console.run(Command(tool, "--version")), out.exitCode == 0
        else { result.append(ToolStatus(name: tool, version: nil)); continue }
        let version = out.stdout.split(separator: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        result.append(ToolStatus(name: tool, version: version.map(String.init) ?? tool))
    }
    return result
}

/// How to install a missing tool with Homebrew, or nil for Homebrew itself (Groundwork never runs a remote
/// install script; the user copies the official command instead).
public func installAction(for tool: String) -> Action? {
    switch tool {
    case "mo":
        let a = Brew.install("mole")
        return Action(title: String(localized: "Install Mole"), command: a.command, summarize: a.summarize)
    case "pipx": return Brew.install("pipx")
    case "npm": return Brew.install("node") // npm ships with Node
    default: return nil
    }
}

/// The official command from brew.sh, shown for the user to copy and run themselves.
public let homebrewInstallCommand = #"/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)""#
