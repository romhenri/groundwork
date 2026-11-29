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
        MenuBarExtra {
            MenuBarContent().environment(model)
        } label: {
            Image(systemName: model.keepAwake.state == .off ? "cup.and.saucer" : "cup.and.saucer.fill")
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor @Observable
final class AppModel {
    let console = Console(runner: ProcessRunner())
    let history = History()
    let keepAwake: KeepAwake
    private(set) var tools: [ToolStatus] = []
    /// The action whose sheet is open.
    var flow: ActionFlow?

    init() {
        keepAwake = KeepAwake(console: console)
        // Never leave a caffeinate (or any other child) running after Groundwork quits.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.keepAwake.stop()
                self?.console.cancelAll()
            }
        }
    }

    func detect() async { tools = await detectTools(console: console) }

    func perform(_ action: Action) { flow = ActionFlow(action, console: console, history: history) }

    /// After an install, look for the tools again so the module comes alive without a relaunch.
    func flowClosed() {
        if tools.contains(where: { !$0.installed }) { Task { await detect() } }
    }
}

struct MenuBarContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            KeepAwakeControls(awake: model.keepAwake)
            Divider()
            HStack {
                Button("Open Groundwork") {
                    openWindow(id: "main")
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(12)
        .frame(width: 300)
    }
}

struct KeepAwakeControls: View {
    let awake: KeepAwake
    @State private var pid = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Keep awake", systemImage: awake.state == .off ? "cup.and.saucer" : "cup.and.saucer.fill")
                    .font(.headline)
                Spacer()
                Text(status).font(.mono(.callout)).foregroundStyle(awake.state == .off ? Color.secondary : Color.clay)
            }
            HStack {
                ForEach([(30, "30 min"), (60, "1 h"), (120, "2 h")], id: \.0) { minutes, label in
                    Button(label) { Task { await awake.run(for: minutes * 60) } }
                }
                Spacer()
                if awake.state != .off { Button("Stop") { awake.stop() } }
            }
            HStack {
                TextField("PID", text: $pid).font(.mono()).frame(width: 80)
                Button("Until process ends") {
                    guard let p = Int32(pid.trimmingCharacters(in: .whitespaces)) else { return }
                    Task { await awake.run(untilPID: p) }
                }
                .disabled(Int32(pid.trimmingCharacters(in: .whitespaces)) == nil)
            }
            if let command = awake.command {
                Text(command.display).font(.mono(.caption)).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .controlSize(.small)
    }

    private var status: String {
        switch awake.state {
        case .off: "Off"
        case .until(let end): "until \(end.formatted(date: .omitted, time: .shortened))"
        case .whileRunning(let pid): "until PID \(pid) exits"
        }
    }
}
