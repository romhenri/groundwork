import AppKit
import GroundworkCore
import SwiftUI

enum Module: String, CaseIterable, Identifiable {
    case overview = "Overview", packages = "Packages", cleanup = "Cleanup", services = "Local Services", system = "System"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .packages: "shippingbox"
        case .cleanup: "externaldrive"
        case .services: "network"
        case .system: "heart.text.square"
        }
    }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("consoleOpen") private var consoleOpen = false

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(Module.allCases, selection: $model.module) { module in
                Label {
                    Text(LocalizedStringKey(module.rawValue))
                } icon: {
                    // Monochrome symbols. The selected row uses the native highlight (the user's system accent):
                    // a clay selection needs NSAccentColorName from an asset catalog, which needs Xcode's actool.
                    Image(systemName: module.symbol).foregroundStyle(.secondary)
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            VStack(spacing: 0) {
                detail(model.module ?? .overview).frame(maxWidth: .infinity, maxHeight: .infinity)
                ConsolePanel(console: model.console, history: model.history, open: $consoleOpen)
            }
        }
        .onAppear { NSApplication.shared.setActivationPolicy(.regular) }
        .onDisappear { NSApplication.shared.setActivationPolicy(.accessory) }
        .sheet(item: $model.flow, onDismiss: model.flowClosed) { flow in ActionSheet(flow: flow) }
        .tint(.clay)
    }

    @ViewBuilder private func detail(_ module: Module) -> some View {
        switch module {
        case .overview: OverviewView(select: { model.module = $0 })
        case .packages:
            if model.isInstalled("brew") == false { MissingTool(tool: "brew") } else { PackagesView() }
        case .services: ServicesView()
        case .cleanup: CleanupView()
        case .system: SystemView()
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

/// Cards for the essentials; each opens its module.
struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @State private var showKeepAwake = false
    let select: (Module) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 12)], spacing: 12) {
                    Card(title: "Free disk", symbol: "externaldrive",
                         value: model.disk.map { bytes($0.free) } ?? "…",
                         detail: model.disk.map { String(localized: "\(Int(($0.usedFraction * 100).rounded()))% used") } ?? "",
                         warn: model.disk?.isLow == true) { select(.cleanup) }
                    Card(title: "Updates", symbol: "shippingbox",
                         value: model.outdated.map(String.init) ?? "…",
                         detail: model.outdated.map { $0 == 0 ? String(localized: "All packages current") : String(localized: "Packages outdated") } ?? "",
                         warn: (model.outdated ?? 0) > 0) { select(.packages) }
                    Card(title: "Services", symbol: "network",
                         value: model.runningServices.map(String.init) ?? "…",
                         detail: String(localized: "Listening ports and brew services"), warn: false) { select(.services) }
                    Card(title: "Keep awake", symbol: "cup.and.saucer",
                         value: model.keepAwake.state == .off ? String(localized: "Off") : String(localized: "On"),
                         detail: model.keepAwake.command?.display ?? String(localized: "From the menu bar"), warn: false) {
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
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                Label(title, systemImage: symbol).foregroundStyle(.secondary)
                Text(value).font(.system(size: 28, weight: .semibold, design: .monospaced))
                    .foregroundStyle(warn ? Color.warning : Color.primary)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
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
        case true?: ScrollView { HealthPanel().padding(16) }
        }
    }
}
