import AppKit
import GroundworkCore
import SwiftUI

/// "Who is using port 3000?": every listening TCP port with its process.
struct ServicesView: View {
    @Environment(AppModel.self) private var model
    @State private var rows: [ServiceRow] = []
    @State private var loading = false
    @State private var error: String?
    @State private var search = ""
    @State private var selection: ServiceRow.ID?

    private var shown: [ServiceRow] {
        guard !search.isEmpty else { return rows }
        return rows.filter { r in
            r.listener.map { "\($0.port)".hasPrefix(search) || $0.process.localizedCaseInsensitiveContains(search) } ?? false
                || r.project?.localizedCaseInsensitiveContains(search) ?? false
                || r.service?.name.localizedCaseInsensitiveContains(search) ?? false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let error {
                Label(error, systemImage: "xmark.octagon").foregroundStyle(Color.danger).padding(10)
            }
            if model.isInstalled("brew") == false {
                Label("Homebrew is not installed, so brew services are not shown. Ports still are.", systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary).padding(8)
            }
            Table(shown, selection: $selection) {
                TableColumn("Port") { r in Text(r.listener.map { String($0.port) } ?? "").font(.mono()) }.width(70)
                TableColumn("Process") { r in
                    HStack(spacing: 6) {
                        Text(r.project ?? r.listener?.process ?? r.service?.name ?? "").lineLimit(1)
                        if r.project != nil, let l = r.listener { Text(l.process).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                        if let s = r.service, r.listener != nil { Text("brew: \(s.name)").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                TableColumn("PID") { r in
                    Text((r.listener?.pid ?? r.service?.pid).map(String.init) ?? "").font(.mono(.callout)).foregroundStyle(.secondary)
                }
                .width(70)
                TableColumn("Status") { r in
                    if let s = r.service { ServiceStatus(status: s.status) } else { Text("listening").foregroundStyle(.secondary) }
                }
                .width(100)
                TableColumn("Address") { r in
                    Text(r.listener?.addresses.joined(separator: ", ") ?? "").font(.mono(.callout)).foregroundStyle(.secondary)
                }
                TableColumn("") { r in
                    HStack(spacing: 6) {
                        if let l = r.listener {
                            Button { NSWorkspace.shared.open(l.url) } label: { Image(systemName: "safari") }
                                .buttonStyle(.borderless).help("Open localhost:\(String(l.port))")
                        }
                        if let s = r.service { ServiceButtons(service: s) }
                    }
                }
                .width(min: 40, ideal: 170)
            }
            .contextMenu(forSelectionType: ServiceRow.ID.self) { ids in
                if let r = rows.first(where: { ids.contains($0.id) }) {
                    if let l = r.listener {
                        Button("Open localhost:\(String(l.port))") { NSWorkspace.shared.open(l.url) }
                        Button("Stop \(l.process)…", role: .destructive) { model.perform(Ports.stop(l)) }
                    }
                    if let s = r.service {
                        Divider()
                        if s.isRunning {
                            Button("Restart \(s.name)") { model.perform(Brew.service(.restart, s)) }
                            Button("Stop \(s.name)") { model.perform(Brew.service(.stop, s)) }
                        } else {
                            Button("Start \(s.name)") { model.perform(Brew.service(.start, s)) }
                        }
                    }
                }
            } primaryAction: { ids in
                if let l = rows.first(where: { ids.contains($0.id) })?.listener { NSWorkspace.shared.open(l.url) }
            }
            .overlay {
                if loading && rows.isEmpty { ProgressView() }
                else if !loading && rows.isEmpty && error == nil {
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
            let listeners = try await Ports.load(console: model.console)
            // brew services are optional: Local Services still works without Homebrew.
            let services = (try? await Brew.loadServices(console: model.console)) ?? []
            let projects = (try? await Ports.localServices(among: listeners, services: services, console: model.console)) ?? [:]
            rows = mergeServices(listeners: listeners, services: services, projects: projects)
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = "\(error)"
        }
    }
}
