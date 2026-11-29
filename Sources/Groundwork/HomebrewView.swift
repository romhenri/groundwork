import GroundworkCore
import SwiftUI

struct HomebrewView: View {
    @Environment(AppModel.self) private var model
    @State private var packages: [Package] = []
    @State private var services: [BrewService] = []
    @State private var cacheSize: Int64?
    @State private var loading = false
    @State private var error: String?
    @State private var filter = Filter.all
    @State private var search = ""
    @State private var selection: Package.ID?
    @State private var installName = ""
    @State private var showInstall = false

    enum Filter: String, CaseIterable {
        case all = "All", outdated = "Outdated", formulae = "Formulae", casks = "Casks", services = "Services"
    }

    private var outdated: [Package] { packages.filter(\.isOutdated) }

    private var shown: [Package] {
        packages.filter { p in
            let kept = switch filter {
            case .all: true
            case .outdated: p.isOutdated
            case .formulae: p.kind == .formula
            case .casks: p.kind == .cask
            case .services: false
            }
            return kept && (search.isEmpty || p.name.localizedCaseInsensitiveContains(search) || p.summary.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Filter", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { f in
                        Group { if f == .outdated && !outdated.isEmpty { Text("Outdated (\(outdated.count))") } else { Text(LocalizedStringKey(f.rawValue)) } }.tag(f)
                    }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                if let cacheSize {
                    Text("Cache \(ByteCountFormatter.string(fromByteCount: cacheSize, countStyle: .file))")
                        .font(.mono(.callout)).foregroundStyle(.secondary)
                }
                Button("Clean up…") { model.perform(Brew.cleanup) }
            }
            .padding(10)
            if let error {
                Label(error, systemImage: "xmark.octagon").foregroundStyle(Color.danger).padding(.horizontal, 10)
            }
            if filter == .services { servicesTable } else { packagesTable }
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Search packages")
        .toolbar {
            Button { showInstall = true } label: { Label("Install", systemImage: "plus") }
                .help("Install a package")
                .popover(isPresented: $showInstall) {
                    HStack {
                        TextField("Formula or cask name", text: $installName).font(.mono()).frame(width: 220)
                            .onSubmit(install)
                        Button("Install", action: install).disabled(installName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .padding()
                }
            Button { model.perform(Brew.upgradeAll(count: outdated.count)) } label: {
                Label("Upgrade all", systemImage: "arrow.up.circle")
            }
            .help("Upgrade all outdated packages")
            .disabled(outdated.isEmpty)
            Button { Task { await load() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .keyboardShortcut("r").disabled(loading)
        }
        .task { await load() }
        .onChange(of: model.flow == nil) { _, closed in if closed { Task { await load() } } }
    }


    private var packagesTable: some View {
        Table(shown, selection: $selection) {
            TableColumn("Name") { p in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(p.name).font(.mono())
                        if p.pinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary).help("Pinned") }
                    }
                    if !p.summary.isEmpty { Text(p.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
            TableColumn("Kind") { p in Text(p.kind == .cask ? "Cask" : "Formula").foregroundStyle(.secondary) }
                .width(70)
            TableColumn("Installed") { p in Text(p.installedVersion).font(.mono(.callout)) }.width(min: 80, ideal: 110)
            TableColumn("Latest") { p in
                Text(p.latestVersion ?? "").font(.mono(.callout)).foregroundStyle(Color.warning)
            }
            .width(min: 80, ideal: 110)
        }
        .contextMenu(forSelectionType: Package.ID.self) { ids in
            if let p = packages.first(where: { ids.contains($0.id) }) {
                if p.isOutdated { Button("Upgrade \(p.name)") { model.perform(Brew.upgrade(p)) } }
                Button("Uninstall \(p.name)…", role: .destructive) { model.perform(Brew.uninstall(p)) }
            }
        }
        .overlay { if loading && packages.isEmpty { ProgressView() } }
    }

    private var servicesTable: some View {
        Table(services) {
            TableColumn("Service") { s in Text(s.name).font(.mono()) }
            TableColumn("Status") { s in ServiceStatus(status: s.status) }.width(110)
            TableColumn("PID") { s in Text(s.pid.map(String.init) ?? "").font(.mono(.callout)).foregroundStyle(.secondary) }
                .width(70)
            TableColumn("") { s in ServiceButtons(service: s) }.width(min: 150, ideal: 170)
        }
        .overlay { if !loading && services.isEmpty { ContentUnavailableView("No Homebrew services", systemImage: "gearshape.2") } }
    }

    private func install() {
        let name = installName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        showInstall = false
        installName = ""
        model.perform(Brew.install(name))
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            packages = try await Brew.loadPackages(console: model.console)
            services = try await Brew.loadServices(console: model.console)
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = "\(error)"
        }
        cacheSize = try? await Brew.cacheSize(console: model.console)
    }
}

struct ServiceStatus: View {
    let status: BrewService.Status

    var body: some View {
        let color: Color = switch status {
        case .started: .success
        case .error: .danger
        case .scheduled: .warning
        default: .secondary
        }
        Label(LocalizedStringKey(status == .notLoaded ? "not loaded" : status.rawValue), systemImage: "circle.fill")
            .labelStyle(StatusDot(color: color))
    }

    private struct StatusDot: LabelStyle {
        let color: Color
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 5) {
                configuration.icon.font(.system(size: 7)).foregroundStyle(color)
                configuration.title.foregroundStyle(.secondary)
            }
        }
    }
}

/// Start, or stop and restart, through the action flow.
struct ServiceButtons: View {
    @Environment(AppModel.self) private var model
    let service: BrewService

    var body: some View {
        HStack(spacing: 6) {
            if service.isRunning {
                Button("Restart") { model.perform(Brew.service(.restart, service)) }
                Button("Stop") { model.perform(Brew.service(.stop, service)) }
            } else {
                Button("Start") { model.perform(Brew.service(.start, service)) }
            }
        }
        .controlSize(.small)
    }
}
