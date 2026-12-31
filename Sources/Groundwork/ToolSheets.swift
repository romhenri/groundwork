import AppKit
import GroundworkCore
import SwiftUI

/// Adds a CLI: type its name, Groundwork reads its `--help`, you pick the commands that go on its page.
struct AddToolSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var found: ToolDiscovery?
    @State private var name = ""
    @State private var picked: Set<ToolCommand.ID> = []
    @State private var error: String?
    @State private var lookup: Task<Void, Never>?

    /// A name as in a shell, or a full path; `~` works too.
    private var executable: String {
        let text = typed.trimmingCharacters(in: .whitespaces)
        return text.hasPrefix("~/") ? (text as NSString).expandingTildeInPath : text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a CLI tool").font(.title3.bold())
            HStack {
                TextField("Command, e.g. gh", text: $typed).font(.mono()).textFieldStyle(.roundedBorder)
                    .onSubmit(find)
                    .onChange(of: typed) { reset() }
                Button("Choose…", action: choose).help("Pick the executable, for tools outside the usual folders")
            }
            if let found {
                results(found)
            } else if lookup != nil {
                HStack { ProgressView().controlSize(.small); Text("Reading its commands…").foregroundStyle(.secondary) }
            } else if let error {
                Label(error, systemImage: "xmark.octagon").foregroundStyle(Color.danger)
            } else {
                Text(executable.isEmpty ? "Any command-line tool installed on this Mac gets its own page."
                     : "Runs `\(Command(executable, "--version").display)` and `\(Command(executable, "--help").display)` to find its commands.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                if let found {
                    Button("Add") { add(found) }.keyboardShortcut(.defaultAction)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                } else {
                    Button("Find commands", action: find).keyboardShortcut(.defaultAction).disabled(executable.isEmpty || lookup != nil)
                }
            }
        }
        .padding(20)
        .frame(width: 520)
        .onDisappear { lookup?.cancel() }
    }

    @ViewBuilder private func results(_ found: ToolDiscovery) -> some View {
        Form {
            TextField("Name", text: $name)
            if let version = found.version { LabeledContent("Version") { Text(version).lineLimit(1) } }
        }
        .textFieldStyle(.roundedBorder)
        if found.commands.isEmpty {
            Text("Its help doesn't list commands in a way Groundwork can read. Add it, then type the ones you use on its page.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else {
            HStack {
                Text("\(picked.count) of \(found.commands.count) commands").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("All") { picked = Set(found.commands.map(\.id)) }
                Button("None") { picked = [] }
            }
            List(found.commands) { command in
                Toggle(isOn: Binding(get: { picked.contains(command.id) },
                                     set: { if $0 { picked.insert(command.id) } else { picked.remove(command.id) } })) {
                    HStack {
                        Text(command.arguments.joined(separator: " ")).font(.mono(.callout))
                        Text(command.detail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .listStyle(.bordered).frame(height: 260)
        }
    }

    private func reset() {
        lookup?.cancel()
        lookup = nil
        found = nil
        error = nil
    }

    private func find() {
        let target = executable
        guard !target.isEmpty, lookup == nil, found == nil else { return }
        error = nil
        let file = (target as NSString).lastPathComponent
        if file == "mo" { error = String(localized: "Mole already has its own page."); return }
        if model.toolStore.tool(target) != nil { error = String(localized: "\(target) already has its own page."); return }
        lookup = Task {
            do {
                let result = try await discoverTool(target, console: model.console)
                guard !Task.isCancelled else { return }
                name = file
                picked = Set(result.commands.map(\.id))
                found = result
            } catch {
                guard !Task.isCancelled else { return }
                self.error = if case CLIError.notFound = error {
                    String(localized: "\(target) was not found. Install it first, or choose its file.")
                } else { "\(error)" }
            }
            lookup = nil
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.showsHiddenFiles = true
        panel.resolvesAliases = false // keep the link: its target moves with every upgrade
        panel.directoryURL = URL(fileURLWithPath: "/usr/local/bin")
        guard panel.runModal() == .OK, let path = panel.url?.path else { return }
        // Prefer the plain name when it already leads to this file.
        let file = (path as NSString).lastPathComponent
        typed = model.console.runner.locate(file) == path ? file : path
    }

    private func add(_ found: ToolDiscovery) {
        let tool = CustomTool(executable: executable, name: name.trimmingCharacters(in: .whitespaces), summary: found.summary,
                              commands: found.commands.filter { picked.contains($0.id) })
        model.toolStore.save(tool)
        model.page = .tool(tool.id)
        dismiss()
    }
}

/// Edits one command, or writes a new one.
struct CommandEditor: View {
    @Environment(\.dismiss) private var dismiss
    let tool: CustomTool
    let command: ToolCommand
    let save: (ToolCommand) -> Void
    @State private var line: String
    @State private var detail: String
    @State private var confirms: Bool
    @State private var dryRun: String

    init(tool: CustomTool, command: ToolCommand, save: @escaping (ToolCommand) -> Void) {
        self.tool = tool
        self.command = command
        self.save = save
        // Command quotes what needs it, so the text splits back into the same arguments.
        _line = State(initialValue: command.arguments.isEmpty ? "" : Command(command.arguments[0], Array(command.arguments.dropFirst())).display)
        _detail = State(initialValue: command.detail)
        _confirms = State(initialValue: command.confirms)
        _dryRun = State(initialValue: command.dryRunOption ?? "")
    }

    private var arguments: [String]? {
        guard var words = splitArguments(line) else { return nil }
        // Pasted with the tool's name in front: `gh pr list`.
        if words.first == tool.executable { words.removeFirst() }
        return words
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tool.commands.contains { $0.id == command.id } ? "Edit command" : "Add command").font(.title3.bold())
            Form {
                // The font goes on the field alone: on the whole row it would change the label too.
                LabeledContent("Command") {
                    TextField("Command", text: $line, prompt: Text(verbatim: "pr list --limit 10")).labelsHidden().font(.mono())
                }
                .onChange(of: line) { if let arguments, looksDestructive(arguments) { confirms = true } }
                LabeledContent("Description") { TextField("Description", text: $detail).labelsHidden() }
                LabeledContent("Dry-run option") {
                    TextField("Dry-run option", text: $dryRun, prompt: Text(verbatim: "--dry-run")).labelsHidden().font(.mono())
                }
                .help("If this command can report what it would do without doing it. Groundwork runs it that way first.")
                Toggle("Ask before running, it removes or changes things", isOn: $confirms)
            }
            .textFieldStyle(.roundedBorder)
            CommandBox(command: Command(tool.executable, arguments ?? []))
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    var edited = command
                    edited.arguments = arguments ?? []
                    edited.detail = detail.trimmingCharacters(in: .whitespaces)
                    edited.confirms = confirms
                    let option = dryRun.trimmingCharacters(in: .whitespaces)
                    edited.dryRunOption = option.isEmpty ? nil : option
                    save(edited)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction).disabled(arguments == nil)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}

/// Edits the page's name and description.
struct ToolEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var tool: CustomTool
    let save: (CustomTool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit name and description").font(.title3.bold())
            Form {
                TextField("Name", text: $tool.name)
                TextField("Description", text: $tool.summary)
            }
            .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save(tool); dismiss() }.keyboardShortcut(.defaultAction)
                    .disabled(tool.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
