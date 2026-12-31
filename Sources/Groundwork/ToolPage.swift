import AppKit
import GroundworkCore
import SwiftUI

/// The page of a CLI the user added, laid out like Mole's: who it is, then a card per command.
struct ToolPage: View {
    @Environment(AppModel.self) private var model
    let tool: CustomTool
    @State private var version: String?
    @State private var search = ""
    @State private var editing: ToolCommand?
    @State private var editingTool = false
    @State private var confirmRemove = false
    @State private var scanning = false
    /// Result of the last look for new commands.
    @State private var note: String?

    private var installed: Bool { model.console.runner.locate(tool.executable) != nil }

    private var shown: [ToolCommand] {
        search.isEmpty ? tool.commands : tool.commands.filter {
            $0.arguments.joined(separator: " ").localizedCaseInsensitiveContains(search) || $0.detail.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if !installed {
                    Label("`\(tool.executable)` was not found on this Mac. Its commands run again once it is installed.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.warning)
                }
                if let error = model.toolStore.saveError {
                    Label(error, systemImage: "xmark.octagon").foregroundStyle(Color.danger)
                }
                commands
            }
            .padding(16)
        }
        .task { version = await toolVersion(tool.executable, console: model.console) }
        .sheet(item: $editing) { command in
            CommandEditor(tool: tool, command: command) { edited in
                var changed = tool
                if let i = changed.commands.firstIndex(where: { $0.id == edited.id }) { changed.commands[i] = edited } else { changed.commands.append(edited) }
                model.toolStore.save(changed)
            }
        }
        .sheet(isPresented: $editingTool) { ToolEditor(tool: tool) { model.toolStore.save($0) } }
        .confirmationDialog("Remove the \(tool.name) page?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) { remove() }
        } message: {
            Text("Only its page and command list go. `\(tool.executable)` stays installed.")
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 20) {
            Image(systemName: tool.symbol).font(.system(size: 64)).foregroundStyle(Color.clay)
            VStack(alignment: .leading, spacing: 4) {
                Text(tool.name).font(.largeTitle.bold())
                if !tool.summary.isEmpty { Text(tool.summary).foregroundStyle(.secondary) }
                if let version { Text(version).font(.mono(.callout)).foregroundStyle(.secondary) }
                if let path = model.console.runner.locate(tool.executable) {
                    Text(path).font(.mono(.caption)).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            Spacer()
            Menu {
                Button("Edit name and description…") { editingTool = true }
                Button("Look for new commands") { Task { await scan() } }.disabled(!installed || scanning)
                Divider()
                Button("Remove page…", role: .destructive) { confirmRemove = true }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.button).buttonStyle(.borderless).menuIndicator(.hidden).fixedSize().help("Page options")
        }
        .padding(16)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
    }

    private var commands: some View {
        GroupBox {
            // Lazy: some CLIs list over a hundred commands.
            LazyVStack(alignment: .leading, spacing: 0) {
                if let note { Text(note).font(.callout).foregroundStyle(.secondary).padding(.bottom, 8) }
                ForEach(shown) { command in
                    CommandRow(tool: tool, command: command, installed: installed, edit: { editing = command }, remove: { remove(command) })
                    if command.id != shown.last?.id { Divider().padding(.vertical, 8) }
                }
                if tool.commands.isEmpty {
                    Text("No commands yet. Add the ones you use.").foregroundStyle(.secondary)
                } else if shown.isEmpty {
                    Text("No command matches “\(search)”.").foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            HStack(spacing: 8) {
                Label("Commands", systemImage: "terminal")
                Spacer()
                ProgressView().controlSize(.small).opacity(scanning ? 1 : 0)
                if tool.commands.count > 8 {
                    TextField("Filter commands", text: $search).textFieldStyle(.roundedBorder).frame(width: 180)
                }
                Button("Add command…") { editing = ToolCommand(arguments: []) }
            }
        }
    }

    private func scan() async {
        scanning = true
        defer { scanning = false }
        do {
            let found = try await discoverTool(tool.executable, console: model.console)
            version = found.version
            // Read again: the page may have been edited or removed during the scan.
            guard var changed = model.toolStore.tool(tool.id) else { return }
            let before = changed.commands.count
            changed.merge(found.commands)
            let added = changed.commands.count - before
            if added > 0 { model.toolStore.save(changed) }
            note = added == 0 ? String(localized: "No new commands found.") : String(localized: "New commands added: \(added)")
        } catch is CancellationError {
        } catch {
            note = "\(error)"
        }
    }

    private func remove(_ command: ToolCommand) {
        model.runs.stop(cardID(tool, command))
        var changed = tool
        changed.commands.removeAll { $0.id == command.id }
        model.toolStore.save(changed)
    }

    private func remove() {
        for command in tool.commands { model.runs.stop(cardID(tool, command)) }
        model.page = .module(.overview)
        model.toolStore.remove(tool.id)
    }
}

/// The card's id for background runs.
private func cardID(_ tool: CustomTool, _ command: ToolCommand) -> String { "tool-\(tool.id)-\(command.id)" }

/// One command, laid out like Mole's: what it does with its buttons, then the command line, where arguments are typed.
private struct CommandRow: View {
    @Environment(AppModel.self) private var model
    let tool: CustomTool
    let command: ToolCommand
    let installed: Bool
    let edit: () -> Void
    let remove: () -> Void
    @State private var typed = ""

    private var card: String { cardID(tool, command) }
    private var extra: [String]? { splitArguments(typed) }

    var body: some View {
        let running = model.runs.running.contains(card)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(command.arguments.isEmpty ? tool.executable : command.arguments.joined(separator: " ")).font(.headline)
                    if !command.detail.isEmpty {
                        Text(command.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                Group {
                    Button("Open in Terminal") { if let extra { model.perform(openInTerminal(tool.command(command, extra: extra)), card: card) } }
                        .help("Open in Terminal, for commands that ask questions or fill the screen")
                    Button("Run…") { if let extra { model.perform(tool.action(command, extra: extra), card: card) } }
                }
                .disabled(!installed || running || extra == nil)
            }
            commandLine
            if extra == nil {
                Label("Close the quote to run this.", systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(Color.warning)
            }
            if let run = model.runs.flow(card) {
                RunStatus(flow: run) { model.runs.stop(card) }
                if !run.output.isEmpty { RunOutput(text: run.output) }
            }
        }
    }

    /// Looks like `CommandBox`, with the arguments typed in place.
    private var commandLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(tool.command(command).display).lineLimit(1).truncationMode(.middle).layoutPriority(1).textSelection(.enabled)
            TextField("Arguments", text: $typed).textFieldStyle(.plain).frame(minWidth: 100)
                .help("Added after the command, passed exactly as typed: quotes work, but variables, wildcards and pipes don't")
            Group {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(tool.command(command, extra: extra ?? []).display, forType: .string)
                } label: { Image(systemName: "doc.on.doc") }
                .help("Copy command")
                Menu {
                    Button("Edit command…", action: edit)
                    Button("Remove from this page", role: .destructive, action: remove)
                } label: { Image(systemName: "ellipsis") }
                .menuStyle(.button).menuIndicator(.hidden).fixedSize().help("Command options")
            }
            .buttonStyle(.borderless)
            .tint(.commandText) // the menu's icon takes the tint, the copy button's the foreground style
        }
        .font(.mono())
        .padding(10)
        .background(Color.consoleBackground, in: RoundedRectangle(cornerRadius: 6))
        .foregroundStyle(Color.commandText)
    }
}

/// What the last run printed, on its card.
private struct RunOutput: View {
    let text: String
    @State private var open = true
    private static let limit = 200

    var body: some View {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        DisclosureGroup("Output", isExpanded: $open) {
            VStack(alignment: .leading, spacing: 4) {
                if lines.count > Self.limit {
                    Text("Last \(Self.limit) lines. The full output is in History.").font(.caption).foregroundStyle(.secondary)
                }
                ScrollView([.vertical, .horizontal]) {
                    Text(lines.suffix(Self.limit).joined(separator: "\n")).font(.mono(.caption)).textSelection(.enabled)
                        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 220)
                .background(Color.consoleBackground, in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }
}
