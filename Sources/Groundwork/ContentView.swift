import GroundworkCore
import SwiftUI

enum Module: String, CaseIterable, Identifiable {
    case overview = "Overview", homebrew = "Homebrew", cleanup = "Cleanup", services = "Local Services"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .homebrew: "shippingbox"
        case .cleanup: "externaldrive"
        case .services: "network"
        }
    }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: Module? = .overview
    @AppStorage("consoleOpen") private var consoleOpen = true

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(Module.allCases, selection: $selection) { module in
                Label {
                    Text(module.rawValue)
                } icon: {
                    // Monochrome symbols. The selected row uses the native highlight (the user's system accent):
                    // a clay selection needs NSAccentColorName from an asset catalog, which needs Xcode's actool.
                    Image(systemName: module.symbol).foregroundStyle(.secondary)
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            VStack(spacing: 0) {
                detail(selection ?? .overview).frame(maxWidth: .infinity, maxHeight: .infinity)
                ConsolePanel(console: model.console, history: model.history, open: $consoleOpen)
            }
        }
        .sheet(item: $model.flow) { flow in ActionSheet(flow: flow, console: model.console) }
        .tint(.clay)
    }

    @ViewBuilder private func detail(_ module: Module) -> some View {
        switch module {
        case .overview: ToolsView(tools: model.tools)
        case .homebrew:
            // Placeholder until the Homebrew packages view lands.
            Button("Clean up Homebrew…") { model.perform(Brew.cleanup) }
        default: ContentUnavailableView(module.rawValue, systemImage: module.symbol, description: Text("Coming soon."))
        }
    }
}

/// Which CLIs were found at launch, with their versions.
struct ToolsView: View {
    let tools: [ToolStatus]

    var body: some View {
        Form {
            Section("Command-line tools") {
                if tools.isEmpty { ProgressView().controlSize(.small) }
                ForEach(tools, id: \.name) { tool in
                    LabeledContent {
                        Text(tool.version ?? "Not installed").font(.mono(.callout))
                            .foregroundStyle(tool.installed ? Color.secondary : Color.warning)
                    } label: {
                        Label(tool.name, systemImage: tool.installed ? "checkmark.circle.fill" : "exclamationmark.circle")
                            .font(.mono())
                            .foregroundStyle(tool.installed ? Color.success : Color.warning)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
