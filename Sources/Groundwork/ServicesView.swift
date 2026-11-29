import AppKit
import GroundworkCore
import SwiftUI

/// "Who is using port 3000?": every listening TCP port with its process.
struct ServicesView: View {
    @Environment(AppModel.self) private var model
    @State private var listeners: [Listener] = []
    @State private var loading = false
    @State private var error: String?
    @State private var search = ""
    @State private var selection: Listener.ID?

    private var shown: [Listener] {
        guard !search.isEmpty else { return listeners }
        return listeners.filter { "\($0.port)".hasPrefix(search) || $0.process.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let error {
                Label(error, systemImage: "xmark.octagon").foregroundStyle(Color.danger).padding(10)
            }
            Table(shown, selection: $selection) {
                TableColumn("Port") { l in Text(String(l.port)).font(.mono()) }.width(70)
                TableColumn("Process") { l in Text(l.process) }
                TableColumn("PID") { l in Text(String(l.pid)).font(.mono(.callout)).foregroundStyle(.secondary) }.width(70)
                TableColumn("User") { l in Text(l.user).foregroundStyle(.secondary) }.width(min: 60, ideal: 110)
                TableColumn("Address") { l in
                    Text(l.addresses.joined(separator: ", ")).font(.mono(.callout)).foregroundStyle(.secondary)
                }
                TableColumn("") { l in
                    Button { NSWorkspace.shared.open(l.url) } label: { Image(systemName: "safari") }
                        .buttonStyle(.borderless).help("Open localhost:\(String(l.port))")
                }
                .width(30)
            }
            .contextMenu(forSelectionType: Listener.ID.self) { ids in
                if let l = listeners.first(where: { ids.contains($0.id) }) {
                    Button("Open localhost:\(String(l.port))") { NSWorkspace.shared.open(l.url) }
                    Button("Stop \(l.process)…", role: .destructive) { model.perform(Ports.stop(l)) }
                }
            } primaryAction: { ids in
                if let l = listeners.first(where: { ids.contains($0.id) }) { NSWorkspace.shared.open(l.url) }
            }
            .overlay {
                if loading && listeners.isEmpty { ProgressView() }
                else if !loading && listeners.isEmpty && error == nil {
                    ContentUnavailableView("Nothing is listening", systemImage: "network.slash")
                }
            }
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Port or process")
        .toolbar {
            Button { Task { await load() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .keyboardShortcut("r").disabled(loading)
        }
        .task { await load() }
        .onChange(of: model.flow == nil) { _, closed in if closed { Task { await load() } } }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            listeners = try await Ports.load(console: model.console)
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = "\(error)"
        }
    }
}
