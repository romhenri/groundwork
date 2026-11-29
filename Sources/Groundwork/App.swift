import AppKit
import GroundworkCore
import SwiftUI

@main
struct GroundworkApp: App {
    @State private var model = AppModel()

    init() {
        if let i = CommandLine.arguments.firstIndex(of: "--render-icon"), i + 1 < CommandLine.arguments.count {
            do { try renderIcon(to: CommandLine.arguments[i + 1]); exit(0) } catch { print(error); exit(1) }
        }
        // Lets `swift run` (no .app bundle) show a regular window and Dock icon.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.applicationIconImage = appIcon
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        Window("Groundwork", id: "main") {
            ContentView().environment(model).frame(minWidth: 820, minHeight: 520)
                .task { await model.detect() }
        }
        MenuBarExtra("Groundwork", systemImage: "square.stack.3d.down.right") {
            MenuBarContent().environment(model)
        }
    }
}

@MainActor @Observable
final class AppModel {
    let console = Console(runner: ProcessRunner())
    let history = History()
    private(set) var tools: [ToolStatus] = []
    /// The action whose sheet is open.
    var flow: ActionFlow?

    func detect() async { tools = await detectTools(console: console) }

    func perform(_ action: Action) { flow = ActionFlow(action, console: console, history: history) }
}

struct MenuBarContent: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Groundwork") {
            openWindow(id: "main")
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
        .keyboardShortcut("o")
        Divider()
        Button("Quit Groundwork") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
    }
}
