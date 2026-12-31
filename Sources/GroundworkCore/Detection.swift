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

/// CLIs Groundwork looks for. brew, docker and mo back whole pages; the rest add rows or cleanups when present.
public let knownTools = ["brew", "docker", "mo", "npm", "pip3", "pipx"]

/// Missing optional tools are normal, not a warning.
public func isOptionalTool(_ name: String) -> Bool { ["docker", "npm", "pip3", "pipx"].contains(name) }

@MainActor
public func detectTools(console: Console, tools: [String] = knownTools) async -> [ToolStatus] {
    var result: [ToolStatus] = []
    for tool in tools {
        guard console.runner.locate(tool) != nil,
              let out = try? await console.run(Command(tool, "--version")), out.exitCode == 0
        else { result.append(ToolStatus(name: tool, version: nil)); continue }
        let version = out.stdout.split(separator: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        // "pip 25.2 from /opt/homebrew/lib/…" -> "pip 25.2": the path is noise in a version column.
        let short = version.map { line -> String in
            let text = String(line)
            return text.range(of: " from /").map { String(text[..<$0.lowerBound]) } ?? text
        }
        result.append(ToolStatus(name: tool, version: short ?? tool))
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
    case "docker": // the CLI alone has no daemon on macOS, so install Docker Desktop, which brings both
        return Action(title: String(localized: "Install Docker"), command: Command("brew", "install", "--cask", "docker-desktop"),
                      summarize: Brew.install("docker-desktop").summarize)
    case "pipx": return Brew.install("pipx")
    case "npm": return Brew.install("node") // npm ships with Node
    case "pip3": return Brew.install("python") // pip ships with Python
    default: return nil
    }
}

/// The official command from brew.sh, shown for the user to copy and run themselves.
public let homebrewInstallCommand = #"/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)""#
