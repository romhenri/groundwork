import Foundation
import Observation

/// One command on a tool's page, e.g. `pr list` of `gh`.
public struct ToolCommand: Codable, Sendable, Hashable, Identifiable {
    public var id = UUID()
    /// What follows the executable, already split into words.
    public var arguments: [String]
    public var detail: String
    /// Always confirms before running, because it removes or changes things.
    public var confirms: Bool
    /// The option that makes this command only report what it would do, e.g. `--dry-run`.
    public var dryRunOption: String?

    public init(arguments: [String], detail: String = "", confirms: Bool? = nil, dryRunOption: String? = nil) {
        self.arguments = arguments
        self.detail = detail
        self.confirms = confirms ?? looksDestructive(arguments)
        self.dryRunOption = dryRunOption
    }
}

/// A CLI the user added. Data only, so it gets its page without any code of its own.
public struct CustomTool: Codable, Sendable, Hashable, Identifiable {
    /// A name looked up like in a shell, or an absolute path.
    public let executable: String
    public var name: String
    public var summary: String
    public var commands: [ToolCommand]

    public var id: String { executable }

    public init(executable: String, name: String? = nil, summary: String = "", commands: [ToolCommand] = []) {
        self.executable = executable
        self.name = name ?? (executable as NSString).lastPathComponent
        self.summary = summary
        self.commands = commands
    }

    /// Its initial (letter or digit) in a square, like Mole's in the sidebar.
    public var symbol: String {
        guard let c = name.lowercased().first, c.isASCII, c.isLetter || c.isNumber else { return "terminal" }
        return "\(c).square"
    }

    /// The exact command, with what the user typed after it.
    public func command(_ c: ToolCommand, extra: [String] = []) -> Command { Command(executable, c.arguments + extra) }

    /// Goes through the same flow as built-in actions. Anything that may remove or change things is confirmed
    /// first, after its dry-run when the command has one. What is typed for this run counts too: `gh repo` is harmless,
    /// `gh repo delete x` is not.
    public func action(_ c: ToolCommand, extra: [String] = []) -> Action {
        let command = command(c, extra: extra)
        var preview: PreviewStep?
        if c.confirms || c.dryRunOption != nil || looksDestructive(extra) {
            let dryRun = c.dryRunOption.map { Command(executable, c.arguments + [$0] + extra) }
            preview = PreviewStep(command: dryRun) { out in
                let lines = (out.stdout + out.stderr).split(separator: "\n").map { plainText(String($0)) }
                    .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                // Never empty: that would mean "nothing to do", which a tool Groundwork doesn't know can't tell us.
                return Preview(items: lines.isEmpty ? [command.display] : lines,
                               message: String(localized: "This runs `\(command.display)`, which may remove or change things. Run?"))
            }
        }
        return Action(title: name, command: command, preview: preview) { _, seconds in
            String(localized: "Finished in \(formatDuration(seconds)).")
        }
    }

    /// Adds commands the tool has gained, keeping the existing ones as the user left them.
    public mutating func merge(_ found: [ToolCommand]) {
        let known = Set(commands.map(\.arguments))
        commands += found.filter { !known.contains($0.arguments) }
    }
}

/// Whether a command's words suggest that it removes something. A default for unknown tools, not a guarantee:
/// every command is shown before it runs either way.
public func looksDestructive(_ arguments: [String]) -> Bool {
    let words: Set = ["clean", "cleanup", "clear", "delete", "del", "destroy", "discard", "down", "drop", "erase", "expunge", "force",
                      "format", "gc", "kill", "nuke", "overwrite", "prune", "purge", "remove", "reset", "revert", "rm", "rmi", "shutdown",
                      "stop", "terminate", "truncate", "uninstall", "unlink", "unpublish", "wipe"]
    return arguments.contains { argument in
        argument == "-f" || argument.lowercased().split(whereSeparator: { "-_:.=".contains($0) }).contains { words.contains(String($0)) }
    }
}

/// Splits what the user typed into arguments, with a shell's quotes and backslashes but nothing else: no
/// variables, globs or pipes, because no shell is involved. nil while a quote is still open.
public func splitArguments(_ text: String) -> [String]? {
    var result: [String] = []
    var word: String?
    var quote: Character?
    var escaped = false
    for ch in text {
        if escaped {
            // Inside double quotes a backslash only escapes a quote or another backslash.
            if quote == "\"", ch != "\"", ch != "\\" { word = (word ?? "") + "\\" }
            word = (word ?? "") + String(ch)
            escaped = false
        } else if ch == "\\", quote != "'" {
            escaped = true
        } else if let q = quote {
            if ch == q { quote = nil } else { word = (word ?? "") + String(ch) }
        } else if ch == "'" || ch == "\"" {
            quote = ch
            word = word ?? ""
        } else if ch.isWhitespace {
            if let w = word { result.append(w); word = nil }
        } else {
            word = (word ?? "") + String(ch)
        }
    }
    guard quote == nil, !escaped else { return nil }
    if let word { result.append(word) }
    return result
}

/// Opens Terminal running `command`, for tools that need a real terminal (pickers, prompts, full-screen UIs).
public func openInTerminal(_ command: Command) -> Action {
    let text = command.display.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    return Action(title: String(localized: "Open in Terminal"),
                  command: Command("osascript", "-e", "tell application \"Terminal\" to do script \"\(text)\"",
                                   "-e", "tell application \"Terminal\" to activate")) { _, _ in
        String(localized: "Opened in Terminal.")
    }
}

/// The tools the user added, persisted as JSON so they survive relaunch.
@MainActor @Observable
public final class ToolStore {
    public static var defaultFile: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Groundwork/tools.json")
    }

    public private(set) var tools: [CustomTool] = []
    /// Why the last change could not be saved.
    public private(set) var saveError: String?
    private let file: URL

    /// `defaults` are there until the first change is saved; from then on the file decides, so a removed one stays removed.
    public init(file: URL = ToolStore.defaultFile, defaults: [CustomTool] = []) {
        self.file = file
        guard let data = try? Data(contentsOf: file) else { tools = defaults; return }
        if let saved = try? JSONDecoder().decode([CustomTool].self, from: data) {
            tools = saved
        } else {
            // Set aside instead of overwritten by the next save: the user wrote what is in it.
            let aside = file.deletingPathExtension().appendingPathExtension("unreadable.json")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: file, to: aside)
        }
    }

    public func tool(_ id: CustomTool.ID) -> CustomTool? { tools.first { $0.id == id } }

    /// Adds the tool, or replaces the one with the same executable in place.
    public func save(_ tool: CustomTool) {
        if let i = tools.firstIndex(where: { $0.id == tool.id }) { tools[i] = tool } else { tools.append(tool) }
        write()
    }

    /// Removes its page. The CLI itself stays installed.
    public func remove(_ id: CustomTool.ID) {
        tools.removeAll { $0.id == id }
        write()
    }

    private func write() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(tools).write(to: file, options: .atomic)
            saveError = nil
        } catch {
            saveError = String(localized: "Could not save your tools: \(error.localizedDescription)")
        }
    }
}
