import Foundation

/// What Groundwork can learn about an unknown CLI by asking it.
public struct ToolDiscovery: Sendable, Equatable {
    public var version: String?
    public var summary: String
    public var commands: [ToolCommand]
    public init(version: String?, summary: String, commands: [ToolCommand]) {
        self.version = version
        self.summary = summary
        self.commands = commands
    }
}

/// Reads a CLI's `--version` and `--help`. Only those two: guesses like `-h` or `help` mean something else to
/// some programs (`shutdown -h` halts the Mac). Throws `CLIError.notFound` when it isn't installed.
@MainActor
public func discoverTool(_ executable: String, console: Console, timeout: Duration = .seconds(10)) async throws -> ToolDiscovery {
    guard console.runner.locate(executable) != nil else { throw CLIError.notFound(executable) }
    let version = await toolVersion(executable, console: console, timeout: timeout)
    let help = try await ask(Command(executable, "--help"), console: console, timeout: timeout)
    // Many tools print their help to stderr or exit non-zero after it.
    let text = help.map { $0.stdout.isEmpty ? $0.stderr : $0.stdout } ?? ""
    let name = (executable as NSString).lastPathComponent
    return ToolDiscovery(version: version, summary: helpSummary(text, tool: name), commands: parseHelp(text, tool: name))
}

/// First line of `--version`, nil when the tool has no such option or isn't installed.
@MainActor
public func toolVersion(_ executable: String, console: Console, timeout: Duration = .seconds(10)) async -> String? {
    guard let out = try? await ask(Command(executable, "--version"), console: console, timeout: timeout), out.exitCode == 0 else { return nil }
    return out.stdout.split(separator: "\n").map { plainText(String($0)).trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
}

/// Runs a query that must not hang the app: an unknown program may ignore the option and wait forever.
/// nil when it timed out.
@MainActor
private func ask(_ command: Command, console: Console, timeout: Duration) async throws -> Collected? {
    let run = Task { try await console.run(command, quiet: true) }
    let timer = Task {
        try await Task.sleep(for: timeout)
        run.cancel()
    }
    defer { timer.cancel() }
    let out = try await withTaskCancellationHandler { try await run.value } onCancel: { run.cancel() }
    try Task.checkCancellation()
    return out.exitCode == nil ? nil : out
}

/// Text without terminal colors or man-style overstrikes (`N\u{8}N`).
func plainText(_ s: String) -> String {
    s.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
        .replacingOccurrences(of: ".\u{8}", with: "", options: .regularExpression)
        .replacingOccurrences(of: "\r", with: "")
}

/// The sentence most CLIs print about themselves around the usage line, or "".
public func helpSummary(_ help: String, tool: String) -> String {
    for raw in plainText(help).components(separatedBy: "\n").prefix(15) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        let lower = line.lowercased()
        // Past this point sentences describe commands, not the tool.
        if line.hasSuffix(":") || line == line.uppercased(), isCommandHeading(line) == true { return "" }
        if line.isEmpty || raw.first?.isWhitespace == true || line.hasSuffix(":") || !line.contains(" ") { continue }
        if lower.hasPrefix("usage") || line.hasPrefix(tool + " ") || line.hasPrefix("-") || line.hasPrefix("[") { continue }
        return line
    }
    return ""
}

/// The commands a CLI lists in its `--help`. Help has no standard, so this reads the layouts common frameworks
/// print (cobra, clap, click, argparse, commander, npm, git, gh) and returns [] for anything else.
public func parseHelp(_ help: String, tool: String) -> [ToolCommand] {
    let lines = plainText(help).replacingOccurrences(of: "\t", with: "    ").components(separatedBy: "\n")
    var listed = Found()
    var examples = Found() // `tool sub …` lines outside any list, for tools like brew that only show those
    var inCommands = false
    var indent: Int? // of the entries in this block; anything deeper is a wrapped description
    var inNames = false // npm: comma-separated names over several lines

    for line in lines {
        let text = line.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { inNames = false; continue }
        let depth = line.prefix { $0 == " " }.count

        // argparse lists its subcommands under "positional arguments", after a `{a,b}` line.
        if inCommands == false, text.hasPrefix("{"), text.contains("}") { inCommands = true; indent = nil; continue }
        if depth == 0 || (text.hasSuffix(":") && !text.contains("  ") && depth < (indent ?? .max)) {
            if let commands = isCommandHeading(text) { inCommands = commands }
            indent = nil
            inNames = false
            if depth == 0, let entry = entry(text, tool: tool, needsPrefix: true) { examples.add(entry) }
            continue
        }
        guard inCommands else {
            if let entry = entry(text, tool: tool, needsPrefix: true) { examples.add(entry) }
            continue
        }
        if inNames || text.wholeMatch(of: /[a-z][\w-]*(, [a-z][\w-]*){2,},?|[a-z][\w-]*,( [a-z][\w-]*,)*/) != nil {
            inNames = true
            for name in text.split(whereSeparator: { ", ".contains($0) }) { listed.add((String(name), "")) }
            continue
        }
        if let indent, depth > indent {
            listed.describe(text) // clap's long help puts the description on its own line
            continue
        }
        if let entry = entry(text, tool: tool, needsPrefix: false) {
            listed.add(entry)
            indent = depth
        }
    }
    let found = listed.entries.isEmpty ? examples : listed
    return found.entries.map { ToolCommand(arguments: [$0.name], detail: $0.detail) }
}

private struct Found {
    var entries: [(name: String, detail: String)] = []

    mutating func add(_ entry: (name: String, detail: String)) {
        guard entry.name != "help" else { return }
        if let i = entries.firstIndex(where: { $0.name == entry.name }) {
            if entries[i].detail.isEmpty { entries[i].detail = entry.detail }
        } else {
            entries.append(entry)
        }
    }

    mutating func describe(_ text: String) {
        if let last = entries.indices.last, entries[last].detail.isEmpty { entries[last].detail = text }
    }
}

/// true for "Available Commands:", false for a heading that ends the list ("Options:"), nil for others, such as
/// git's "start a working area", which group commands within the list.
private func isCommandHeading(_ text: String) -> Bool? {
    let heading = text.lowercased().prefix { $0 != "(" }
    let words = heading.split { !$0.isLetter }
    if words.contains(where: { ["options", "flags", "arguments", "usage", "example", "examples", "environment", "topics", "learn"].contains($0) }) { return false }
    return words.contains { ["command", "commands", "subcommands"].contains($0) } ? true : nil
}

/// `name, alias <args>   description`, with or without the tool's own name in front.
private func entry(_ line: String, tool: String, needsPrefix: Bool) -> (name: String, detail: String)? {
    var text = Substring(line)
    if let usage = text.prefixMatch(of: /[Uu]sage:\s*/) { text = text[usage.range.upperBound...] }
    if text.hasPrefix("$ ") { text = text.dropFirst(2) }
    if text.hasPrefix(tool + " ") {
        text = text.dropFirst(tool.count + 1)
        if text.hasPrefix(" ") { return nil } // `mo      Main menu`: the tool alone
    } else if needsPrefix {
        return nil
    }
    // Arguments never start with a lowercase letter, which is what tells `add <file>` from a sentence.
    let pattern = /([a-z0-9][\w.\-]*(?::[\w.\-]+)*)[*:]?((?:, ?|\|)[\w.\-]+)*(?: [^a-z\s]\S*)*(?:\s{2,}(\S.*))?/
    guard let match = text.wholeMatch(of: pattern) else { return nil }
    return (String(match.1), match.3.map { $0.trimmingCharacters(in: .whitespaces) } ?? "")
}
