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
        .commands {
            CommandMenu("Go") {
                // Sidebar order; the digits run out at ⌘9.
                ForEach(Array((Module.machine.map(Page.module) + model.toolPages).prefix(9).enumerated()), id: \.element) { i, page in
                    Button(model.title(page)) { model.page = page }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                }
                Divider()
                Button("Add CLI tool…") { model.addingTool = true }.keyboardShortcut("n")
            }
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
    /// Sidebar selection, here so menu shortcuts (⌘1…⌘9) can change it.
    var page: Page? = .module(.overview)
    let toolStore = ToolStore(defaults: [.docker])
    /// The sidebar's CLI tools: Docker, Mole, then the ones the user added.
    var toolPages: [Page] {
        let ids = toolStore.tools.map(\.id)
        return ids.filter { $0 == "docker" }.map(Page.tool) + Module.tools.map(Page.module) + ids.filter { $0 != "docker" }.map(Page.tool)
    }
    func title(_ page: Page) -> String {
        switch page {
        case .module(let module): NSLocalizedString(module.rawValue, comment: "")
        case .tool(let id): toolStore.tool(id)?.name ?? id
        }
    }
    /// The add-tool sheet is open.
    var addingTool = false
    /// The action whose sheet is open.
    var flow: ActionFlow?
    /// The card that opened the sheet, if any: Run then closes the sheet and the card shows the progress.
    private(set) var flowCard: String?
    /// For a batch: the other cards whose commands it runs.
    private var flowIncludes: Set<String> = []
    let runs = BackgroundRuns()
    /// Actions waiting to open after the current sheet closes (quick maintenance).
    private var queued: [Action] = []

    // At-a-glance summary shared by Overview and the menu bar. nil = not loaded yet.
    private(set) var disk = DiskSpace.startup()
    private(set) var outdated: Int?
    private(set) var listeners: [Listener]?
    private(set) var runningServices: Int?
    /// The listening processes that are the person's own apps, run from a project folder: PID and project name.
    private(set) var localServices: [Int32: String]?
    private(set) var health: SystemHealth?
    private var refreshing = false
    private var refreshAgain = false

    init() {
        keepAwake = KeepAwake(console: console)
        // Never leave a caffeinate (or any other child) running after Groundwork quits.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.keepAwake.stop()
                self?.console.cancelAll(includingBackground: true)
            }
        }
    }

    /// Detects tools, then reloads the summary: cards that need Mole or npm skip them until detection is done.
    func detect() async {
        tools = await detectTools(console: console)
        await refreshSummary()
    }

    /// nil until detection has run.
    func isInstalled(_ tool: String) -> Bool? { tools.first { $0.name == tool }?.installed }

    /// The last action's command, so closing an install sheet can re-detect tools.
    private var lastCommand: Command?

    func perform(_ action: Action, card: String? = nil, including: Set<String> = []) {
        lastCommand = action.command
        flowCard = card
        flowIncludes = including
        flow = ActionFlow(action, console: console, history: history)
    }

    func runInBackground(_ flow: ActionFlow, card: String) {
        guard let run = runs.start(flow, card: card, including: flowIncludes) else { return }
        Task {
            await run.value
            if runs.running.isEmpty { await refreshSummary() }
        }
    }

    /// Runs actions one after another, each with its own sheet, preview and confirmation.
    func performAll(_ actions: [Action]) {
        guard let first = actions.first else { return }
        queued = Array(actions.dropFirst())
        perform(first)
    }

    /// Homebrew cleanup, then Mole clean when Mole is installed.
    func quickMaintenance() {
        performAll(quickMaintenanceActions(moleInstalled: isInstalled("mo") == true))
    }

    func flowClosed() {
        // After an install, look for the tools again so the module comes alive without a relaunch.
        if lastCommand?.arguments.first == "install" { Task { await detect() } }
        if !queued.isEmpty {
            let next = queued.removeFirst()
            // Let the closing sheet finish dismissing before presenting the next one.
            Task { try? await Task.sleep(for: .milliseconds(300)); perform(next) }
        } else if runs.running.isEmpty { // otherwise the summary refreshes when the background run ends
            Task { await refreshSummary() }
        }
    }

    func refreshSummary() async {
        // A refresh asked for mid-run (e.g. right after detection) runs once more at the end, with fresh inputs.
        guard !refreshing else { refreshAgain = true; return }
        refreshing = true
        defer {
            refreshing = false
            if refreshAgain { refreshAgain = false; Task { await refreshSummary() } }
        }
        disk = DiskSpace.startup()
        if isInstalled("mo") == true { health = try? await Mole.loadStatus(console: console) }
        listeners = try? await Ports.load(console: console)
        let services = (try? await Brew.loadServices(console: console)) ?? []
        runningServices = runningServiceCount(listeners: listeners ?? [], services: services)
        localServices = try? await Ports.localServices(among: listeners ?? [], services: services, console: console)
        if let all = try? await Packages.loadAll(console: console, npm: isInstalled("npm") == true, pipx: false) {
            outdated = all.packages.filter(\.isOutdated).count
        }
    }
}

struct MenuBarContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MenuSummary()
            Divider()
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
        .task { await model.refreshSummary() }
    }
}

/// Free disk, pending updates, active ports and quick maintenance.
struct MenuSummary: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let disk = model.disk {
                LabeledContent("Free disk") {
                    Text(bytes(disk.free)).font(.mono()).foregroundStyle(disk.isLow ? Color.warning : Color.primary)
                }
            }
            LabeledContent("Updates") {
                Text(model.outdated.map(String.init) ?? "…").font(.mono())
                    .foregroundStyle((model.outdated ?? 0) > 0 ? Color.warning : Color.primary)
            }
            if let listeners = model.listeners, !listeners.isEmpty {
                Text("Listening").font(.caption).foregroundStyle(.secondary)
                ForEach(listeners.prefix(6)) { l in
                    HStack {
                        Text(String(l.port)).font(.mono()).frame(width: 52, alignment: .leading)
                        Text(model.localServices?[l.pid] ?? l.process).lineLimit(1).help(l.process)
                        Spacer()
                        Button { NSWorkspace.shared.open(l.url) } label: { Image(systemName: "safari") }.buttonStyle(.borderless).help("Open \(l.location)")
                    }
                    .font(.callout)
                }
                if listeners.count > 6 { Text("and \(listeners.count - 6) more").font(.caption).foregroundStyle(.secondary) }
            }
            Button("Quick maintenance…") {
                openWindow(id: "main")
                NSApplication.shared.activate(ignoringOtherApps: true)
                model.quickMaintenance()
            }
            .disabled(!model.runs.running.isEmpty) // never two cleanups of the same files at once
            .help("Homebrew cleanup and Mole clean, each previewed before anything is removed")
        }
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
                    Button(LocalizedStringKey(label)) { Task { await awake.run(for: minutes * 60) } }
                }
                Button("Until stopped") { Task { await awake.runUntilStopped() } }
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
        case .off: String(localized: "Off")
        case .until(let end): String(localized: "until \(end.formatted(date: .omitted, time: .shortened))")
        case .whileRunning(let pid): String(localized: "until PID \(String(pid)) exits")
        case .untilStopped: String(localized: "until stopped")
        }
    }
}
