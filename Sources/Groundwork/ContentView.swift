import AppKit
import GroundworkCore
import SwiftUI

enum Module: String, CaseIterable, Identifiable {
    // Order of the sidebar and of ⌘1…⌘5: the Mac itself first, then what installed CLI tools provide.
    case overview = "Overview", system = "System", cleanup = "Cleanup", packages = "Packages", services = "Local Services", mole = "Mole"
    var id: Self { self }

    static let machine: [Module] = [.overview, .system, .cleanup, .packages, .services]
    static let tools: [Module] = [.mole]
    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .packages: "shippingbox"
        case .cleanup: "externaldrive"
        case .services: "network"
        case .system: "heart.text.square"
        // CLI tools get their initial in a square (a.square…z.square), like the tools the user adds.
        case .mole: "m.square"
        }
    }
}

/// What the sidebar can select: a built-in page, or the page of a tool the user added.
enum Page: Hashable {
    case module(Module), tool(CustomTool.ID)
}

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("consoleOpen") private var consoleOpen = false

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.page) {
                Section("This Mac") { ForEach(Module.machine) { row(.module($0), symbol: $0.symbol) } }
                Section("CLI tools") {
                    ForEach(model.toolPages, id: \.self) { page in
                        switch page {
                        case .module(let module): row(page, symbol: module.symbol)
                        case .tool(let id): row(page, symbol: model.toolStore.tool(id)?.symbol ?? "terminal")
                        }
                    }
                    // The icon is styled itself, like the rows above: sidebar icons take the tint otherwise.
                    Button { model.addingTool = true } label: {
                        Label { Text("Add tool…") } icon: { Image(systemName: "plus").foregroundStyle(.secondary) }
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .sheet(isPresented: $model.addingTool) { AddToolSheet() }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            VStack(spacing: 0) {
                detail(model.page ?? .module(.overview)).frame(maxWidth: .infinity, maxHeight: .infinity)
                ConsolePanel(console: model.console, history: model.history, open: $consoleOpen)
            }
        }
        .groupBoxStyle(AlignedGroupBoxStyle())
        .onAppear { NSApplication.shared.setActivationPolicy(.regular) }
        .onDisappear { NSApplication.shared.setActivationPolicy(.accessory) }
        .sheet(item: $model.flow, onDismiss: model.flowClosed) { flow in
            ActionSheet(flow: flow, runInBackground: model.flowCard.map { card in { model.runInBackground(flow, card: card) } })
        }
        .tint(.clay)
    }

    private func row(_ page: Page, symbol: String) -> some View {
        Label {
            Text(model.title(page))
        } icon: {
            // Monochrome symbols. The selected row uses the native highlight (the user's system accent):
            // a clay selection needs NSAccentColorName from an asset catalog, which needs Xcode's actool.
            Image(systemName: symbol).foregroundStyle(.secondary)
        }
        .tag(page)
    }

    @ViewBuilder private func detail(_ page: Page) -> some View {
        switch page {
        case .module(let module): detail(module)
        case .tool(let id):
            // .id: each tool's page starts fresh instead of inheriting the last one's typed arguments.
            if let tool = model.toolStore.tool(id) { ToolPage(tool: tool).id(id) }
        }
    }

    @ViewBuilder private func detail(_ module: Module) -> some View {
        switch module {
        case .overview: OverviewView(select: { model.page = .module($0) })
        case .packages:
            if model.isInstalled("brew") == false { MissingTool(tool: "brew") } else { PackagesView() }
        case .services: ServicesView()
        case .cleanup: CleanupView()
        case .system: SystemView()
        case .mole: MoleView()
        }
    }
}

/// Which CLIs were found at launch, with their versions.
struct ToolsView: View {
    @Environment(AppModel.self) private var model
    let tools: [ToolStatus]

    var body: some View {
        GroupBox("Command-line tools") {
            VStack(alignment: .leading, spacing: 8) {
                if tools.isEmpty { ProgressView().controlSize(.small) }
                ForEach(tools, id: \.name) { tool in
                    LabeledContent {
                        HStack {
                            Group { if let v = tool.version { Text(v) } else { Text("Not installed") } }
                                .font(.mono(.callout))
                                .foregroundStyle(tool.installed || isOptionalTool(tool.name) ? Color.secondary : Color.warning)
                            if !tool.installed, let install = installAction(for: tool.name) {
                                Button("Install…") { model.perform(install) }.controlSize(.small)
                                    .disabled(model.isInstalled("brew") != true)
                            }
                        }
                    } label: {
                        Label(tool.name, systemImage: tool.installed ? "checkmark.circle.fill" : "exclamationmark.circle")
                            .font(.mono())
                            .foregroundStyle(tool.installed ? Color.success : isOptionalTool(tool.name) ? Color.secondary : Color.warning)
                    }
                }
            }
        }
    }
}

/// Shown instead of a module whose CLI is missing: Mole installs through brew, Homebrew only shows its command.
struct MissingTool: View {
    @Environment(AppModel.self) private var model
    let tool: String

    private var brewInstalled: Bool { model.isInstalled("brew") == true }

    var body: some View {
        VStack(spacing: 14) {
            if let install = installAction(for: tool) {
                Image(systemName: "shippingbox").font(.largeTitle).foregroundStyle(.secondary)
                Text("Mole is not installed. Install with brew?").font(.title3)
                CommandBox(command: install.command).frame(maxWidth: 420)
                Button("Install") { model.perform(install) }.keyboardShortcut(.defaultAction).disabled(!brewInstalled)
                if !brewInstalled { Text("Homebrew is needed first.").foregroundStyle(.secondary) }
            } else {
                Image(systemName: "mug").font(.largeTitle).foregroundStyle(.secondary)
                Text("Homebrew is not installed.").font(.title3)
                Text("Groundwork needs Homebrew. Run the official installer from brew.sh in Terminal, then relaunch:")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                CommandBox(text: homebrewInstallCommand).frame(maxWidth: 560)
            }
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Mole's memory pressure in words: "normal", "warn", "critical".
func pressureLabel(_ pressure: String) -> String {
    switch pressure {
    case "normal": String(localized: "normal pressure")
    case "warn": String(localized: "under pressure")
    case "critical": String(localized: "critical pressure")
    default: pressure
    }
}

func pressureColor(_ pressure: String) -> Color {
    switch pressure {
    case "warn": .warning
    case "critical": .danger
    default: .primary
    }
}

/// "2 local services - Listening ports": the person's own apps, apart from everything else that listens.
func servicesDetail(local: Int?) -> String {
    switch local {
    case nil: String(localized: "Listening ports")
    case 1?: String(localized: "1 local service - Listening ports")
    case let n?: String(localized: "\(n) local services - Listening ports")
    }
}

func localServicesColor(_ count: Int) -> Color {
    switch LocalServicesLoad(count: count) {
    case .normal: .primary
    case .warning: .warning
    case .critical: .danger
    }
}

/// Cards for the essentials; each opens its module.
struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @State private var showKeepAwake = false
    let select: (Module) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Row 1: Disk, Memory, Updates. Row 2: Mole score, Services, Keep awake.
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                    Card(title: "Free disk", symbol: "externaldrive",
                         value: model.disk.map { bytes($0.free) } ?? "…",
                         detail: model.disk.map { String(localized: "\(Int(($0.usedFraction * 100).rounded()))% used") } ?? "",
                         warn: model.disk?.isLow == true) { select(.cleanup) }
                    Card(title: "Memory", symbol: "memorychip",
                         value: model.health.map { "\(Int($0.memoryUsedPercent.rounded()))%" } ?? "…",
                         detail: model.health.map { String(localized: "\(bytes($0.memoryUsed)) of \(bytes($0.memoryTotal)) · \(pressureLabel($0.memoryPressure))") } ?? "",
                         warn: false, valueColor: model.health.map { pressureColor($0.memoryPressure) }) { select(.system) }
                    Card(title: "Updates", symbol: "shippingbox",
                         value: model.outdated.map(String.init) ?? "…",
                         detail: model.outdated.map { $0 == 0 ? String(localized: "All packages current") : String(localized: "Packages outdated") } ?? "",
                         warn: (model.outdated ?? 0) > 0) { select(.packages) }
                    Card(title: "Mole score", symbol: "heart.text.square",
                         value: model.health.map { String($0.score) } ?? "…",
                         detail: model.health?.message ?? "", warn: false,
                         valueColor: model.health.map { healthColor($0.score) }) { select(.system) }
                    Card(title: "Services", symbol: "network",
                         value: model.runningServices.map(String.init) ?? "…",
                         detail: servicesDetail(local: model.localServices?.count), warn: false,
                         valueColor: model.localServices.map { localServicesColor($0.count) }) { select(.services) }
                    Card(title: "Keep awake", symbol: model.keepAwake.state == .off ? "cup.and.saucer" : "cup.and.saucer.fill",
                         value: model.keepAwake.state == .off ? String(localized: "Off") : String(localized: "On"),
                         detail: model.keepAwake.command?.display ?? String(localized: "From the menu bar"), warn: false,
                         active: model.keepAwake.state != .off) {
                        showKeepAwake = true
                    }
                    .popover(isPresented: $showKeepAwake) { KeepAwakeControls(awake: model.keepAwake).padding().frame(width: 300) }
                }
                ToolsView(tools: model.tools)
            }
            .padding(16)
        }
        .task { await model.refreshSummary() }
    }
}

private struct Card: View {
    let title: LocalizedStringKey
    let symbol: String
    let value: String
    let detail: String
    let warn: Bool
    /// Overrides the warning color, e.g. the health score's green, yellow or red.
    var valueColor: Color? = nil
    /// Fills the card with cappuccino, for Keep awake while it is on.
    var active = false
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                Label(title, systemImage: symbol).foregroundStyle(active ? Color.espresso : Color.secondary)
                Text(value).font(.system(size: 28, weight: .semibold, design: .monospaced))
                    .foregroundStyle(active ? Color.espresso : valueColor ?? (warn ? Color.warning : Color.primary))
                Text(detail).font(.caption).foregroundStyle(active ? Color.espresso : Color.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(active ? AnyShapeStyle(Color.cappuccino) : AnyShapeStyle(.quaternary.opacity(0.5)), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// System health from Mole, live while visible.
struct SystemView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.isInstalled("mo") {
        case nil: ProgressView()
        case false?: MissingTool(tool: "mo")
        case true?:
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HealthPanel()
                    MemoryByProgram()
                }
                .padding(16)
            }
        }
    }
}

/// Programs using the most RAM, each app counted with all its helper processes.
struct MemoryByProgram: View {
    @Environment(AppModel.self) private var model
    @State private var groups: [ProcessGroup] = []
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                if let error { Label(error, systemImage: "xmark.octagon").foregroundStyle(Color.danger) }
                let top = Array(groups.prefix(12))
                let largest = max(top.first?.bytes ?? 1, 1)
                ForEach(top) { g in
                    HStack {
                        Text(g.name).lineLimit(1).frame(width: 200, alignment: .leading)
                        GeometryReader { geo in
                            RoundedRectangle(cornerRadius: 3).fill(Color.clay.opacity(0.75))
                                .frame(width: max(2, geo.size.width * CGFloat(g.bytes) / CGFloat(largest)))
                        }
                        .frame(height: 10)
                        Text(g.pids.count == 1 ? String(localized: "1 process") : String(localized: "\(g.pids.count) processes"))
                            .font(.caption).foregroundStyle(.secondary).frame(width: 90, alignment: .trailing)
                        Text(bytes(g.bytes)).font(.mono(.callout)).frame(width: 90, alignment: .trailing)
                    }
                }
                if top.isEmpty && loading { ProgressView().frame(maxWidth: .infinity) }
            }
        } label: {
            HStack {
                Label("Memory by program", systemImage: "memorychip")
                Spacer()
                ProgressView().controlSize(.small).opacity(loading ? 1 : 0)
                Button { Task { await load() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help("Refresh").disabled(loading)
            }
        }
        .task { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            groups = try await Processes.load(console: model.console)
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = "\(error)"
        }
    }
}
