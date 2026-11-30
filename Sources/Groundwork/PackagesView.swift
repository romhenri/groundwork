import GroundworkCore
import SwiftUI

struct PackagesView: View {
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
    @State private var installKind = Package.Kind.formula
    @State private var problems: [String] = []

    enum Filter: String, CaseIterable {
        case all = "All", outdated = "Outdated", homebrew = "Homebrew", npm = "npm", pipx = "pipx", services = "Services"
    }

    private var outdated: [Package] { packages.filter(\.isOutdated) }

    private var shown: [Package] {
        packages.filter { p in
            let kept = switch filter {
            case .all: true
            case .outdated: p.isOutdated
            case .homebrew: p.kind.isBrew
            case .npm: p.kind == .npm
            case .pipx: p.kind == .pipx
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
            ForEach(problems, id: \.self) { problem in
                Label(problem, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(Color.warning)
                    .lineLimit(2).padding(.horizontal, 10)
            }
            if filter == .services { servicesTable } else { packagesTable }
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Search packages")
        .toolbar {
            Button { installKind = filter == .npm ? .npm : filter == .pipx ? .pipx : .formula; showInstall = true } label: { Label("Install", systemImage: "plus") }
                .help("Install a package")
                .popover(isPresented: $showInstall) {
                    HStack {
                        Picker("Manager", selection: $installKind) {
                            Text("Homebrew").tag(Package.Kind.formula)
                            if model.isInstalled("npm") == true { Text("npm").tag(Package.Kind.npm) }
                            if model.isInstalled("pipx") == true { Text("pipx").tag(Package.Kind.pipx) }
                        }
                        .labelsHidden().fixedSize()
                        TextField("Package name", text: $installName).font(.mono()).frame(width: 200)
                            .onSubmit(install)
                        Button("Install", action: install).disabled(installName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .padding()
                }
            Button { model.performAll(upgradeAllActions) } label: {
                Label("Upgrade all", systemImage: "arrow.up.circle")
            }
            .help("Upgrade all outdated packages")
            .disabled(upgradeAllActions.isEmpty)
            Button { Task { await load() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .keyboardShortcut("r").disabled(loading)
        }
        .task { await load() }
        .onChange(of: model.tools) { Task { await load() } } // npm/pipx rows need detection to have run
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
            TableColumn("Kind") { p in Text(LocalizedStringKey(p.kind.label)).foregroundStyle(.secondary) }
                .width(70)
            TableColumn("Installed") { p in Text(p.installedVersion).font(.mono(.callout)) }.width(min: 80, ideal: 110)
            TableColumn("Latest") { p in
                Text(p.latestVersion ?? "").font(.mono(.callout)).foregroundStyle(Color.warning)
            }
            .width(min: 80, ideal: 110)
        }
        .contextMenu(forSelectionType: Package.ID.self) { ids in
            if let p = packages.first(where: { ids.contains($0.id) }) {
                if p.isOutdated || p.kind == .pipx { Button("Upgrade \(p.name)") { model.perform(Packages.upgrade(p)) } }
                Button("Uninstall \(p.name)…", role: .destructive) { model.perform(Packages.uninstall(p)) }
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

    /// One upgrade per manager in the current filter, each with its own sheet. pipx can't list what is
    /// outdated, so it is included whenever pipx apps are in view.
    private var upgradeAllActions: [Action] {
        let wants = { (k: Package.Kind) in
            switch filter {
            case .homebrew: k.isBrew
            case .npm: k == .npm
            case .pipx: k == .pipx
            default: true
            }
        }
        let brew = outdated.filter { $0.kind.isBrew && wants($0.kind) }.count
        let npm = outdated.filter { $0.kind == .npm && wants(.npm) }.count
        return (brew > 0 ? [Brew.upgradeAll(count: brew)] : [])
            + (npm > 0 ? [Npm.updateAll(count: npm)] : [])
            + (wants(.pipx) && packages.contains { $0.kind == .pipx } ? [Pipx.upgradeAll] : [])
    }

    private func install() {
        let name = installName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        showInstall = false
        installName = ""
        model.perform(Packages.install(name, with: installKind))
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            (packages, problems) = try await Packages.loadAll(console: model.console, npm: model.isInstalled("npm") == true,
                                                              pipx: model.isInstalled("pipx") == true)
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
