import GroundworkCore
import SwiftUI

/// The disk: how full it is, where the space went, past cleanups, and the cache cleanups (also on their own page).
struct CleanupView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StorageSection()
                if model.isInstalled("mo") == true {
                    DiskMapView()
                } else {
                    GroupBox {
                        Text("The disk map uses Mole (`mo analyze`). Install Mole from the Mole page to see it.").foregroundStyle(.secondary)
                    } label: { Label("Disk map", systemImage: "chart.bar.xaxis") }
                }
                CleanupHistory()
                // Also on its own page; here so the whole disk story ends with what can be cleaned.
                EstimateList(title: "Targeted cleanups", symbol: "scope",
                             entries: CleanupTarget.available(runner: model.console.runner).map(EstimateEntry.init))
            }
            .padding(16)
        }
    }
}

/// The startup disk at a glance: free, used, total, and what macOS can free by itself.
private struct StorageSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        GroupBox {
            if let d = model.disk {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(bytes(d.free)).font(.system(size: 30, weight: .semibold, design: .monospaced))
                            .foregroundStyle(d.isLow ? Color.warning : Color.primary)
                        Text("free of \(bytes(d.total))").foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int((d.usedFraction * 100).rounded()))% used").font(.mono(.callout))
                            .foregroundStyle(d.isLow ? Color.warning : Color.secondary)
                    }
                    StorageBar(disk: d)
                    HStack(spacing: 16) {
                        Legend(color: d.isLow ? .warning : .clay, label: "Used", value: bytes(d.used))
                        if d.purgeable > 0 {
                            Legend(color: .clay.opacity(0.35), label: "Purgeable by macOS", value: bytes(d.purgeable))
                        }
                        Legend(color: .secondary.opacity(0.25), label: "Free", value: bytes(d.free - d.purgeable))
                    }
                    .font(.callout)
                    if d.isLow {
                        Label("The disk is more than 85% full. Estimate the cleanups below to see what can go.", systemImage: "exclamationmark.triangle")
                            .font(.callout).foregroundStyle(Color.warning)
                    }
                }
            } else {
                Text("Could not read the startup disk.").foregroundStyle(.secondary)
            }
        } label: { Label("Storage", systemImage: "internaldrive") }
        .task { await model.refreshSummary() }
    }
}

private struct StorageBar: View {
    let disk: DiskSpace

    var body: some View {
        GeometryReader { geo in
            let total = CGFloat(max(disk.total, 1))
            HStack(spacing: 0) {
                Rectangle().fill(disk.isLow ? Color.warning : Color.clay)
                    .frame(width: geo.size.width * CGFloat(disk.used) / total)
                Rectangle().fill(Color.clay.opacity(0.35))
                    .frame(width: geo.size.width * CGFloat(disk.purgeable) / total)
                Rectangle().fill(Color.secondary.opacity(0.25))
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .frame(height: 14)
    }
}

private struct Legend: View {
    let color: Color
    let label: LocalizedStringKey
    let value: String

    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(label).foregroundStyle(.secondary)
            Text(value).font(.mono(.callout))
        }
    }
}

/// A cleanup that can be estimated, then run.
struct EstimateEntry: Identifiable {
    let id: String
    let title: String
    let detail: String
    /// What runs for real; shown so you know exactly what Groundwork will do.
    let command: Command
    /// nil when there is nothing to measure beforehand (Mole's uninstall picker is its own preview).
    let estimate: (@MainActor (Console) async throws -> Estimate)?
    /// nil when the real run happens in Terminal.
    let action: (Estimate) -> Action?

    init(_ task: MoleTask) {
        id = "mo-" + task.id
        title = task.title
        detail = task.explanation
        command = task.action?.command ?? task.terminalCommand!
        estimate = task.dryRun == nil ? nil : task.estimate
        action = { e in task.action?.confirming(e) }
    }

    init(_ target: CleanupTarget) {
        id = target.id
        title = target.name
        detail = target.detail
        command = target.command
        estimate = target.estimate
        action = target.action
    }
}

/// Rows of estimate-then-run cleanups, with a total for what has been estimated.
struct EstimateList: View {
    @Environment(AppModel.self) private var model
    let title: LocalizedStringKey
    let symbol: String
    let entries: [EstimateEntry]
    @State private var estimates: [String: Estimate] = [:]
    @State private var errors: [String: String] = [:]
    @State private var busy: Set<String> = []

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 0) {
                if let run = model.runs.flow(batchCard) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Clear all").font(.headline)
                        RunStatus(flow: run) { model.runs.stop(batchCard) }
                    }
                    Divider().padding(.vertical, 8)
                }
                ForEach(entries) { entry in
                    row(entry)
                    if entry.id != entries.last?.id { Divider().padding(.vertical, 8) }
                }
                if entries.isEmpty { Text("None of the supported tools are installed.").foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                if !estimates.isEmpty {
                    Text("\(bytes(estimates.values.reduce(0) { $0 + $1.bytes })) can be freed")
                        .font(.mono(.callout)).foregroundStyle(Color.success)
                }
                Button("Estimate all") { Task { for e in entries where e.estimate != nil { await estimate(e) } } }
                    .controlSize(.small).disabled(!busy.isEmpty)
                Button("Clear all…") { Task { await clearAll() } }
                    .controlSize(.small).disabled(!busy.isEmpty || isRunningAny || !entries.contains(where: runsHere))
                    .help("Estimates what is missing, then asks once before running every cleanup that doesn't need Terminal")
            }
        }
        // A run makes its estimate stale.
        .onChange(of: model.runs.running) { _, running in
            for id in running { estimates[id] = nil }
        }
    }

    private func row(_ entry: EstimateEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title).font(.headline)
                    Text(entry.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                ProgressView().controlSize(.small).opacity(busy.contains(entry.id) ? 1 : 0) // fixed space: buttons never shift
                if entry.estimate != nil {
                    Button("Estimate") { Task { await estimate(entry) } }.disabled(busy.contains(entry.id) || model.runs.running.contains(entry.id))
                }
                runButton(entry).disabled(busy.contains(entry.id) || model.runs.running.contains(entry.id))
            }
            CommandBox(command: entry.command)
            if let run = model.runs.flow(entry.id) {
                RunStatus(flow: run) { model.runs.stop(entry.id) }
            } else if let error = errors[entry.id] {
                Label(error, systemImage: "xmark.octagon").font(.callout).foregroundStyle(Color.danger)
            } else if let e = estimates[entry.id] {
                if e.isEmpty {
                    Label("Nothing to clean.", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                } else {
                    DisclosureGroup {
                        ForEach(e.items, id: \.self) { Text($0).font(.mono(.caption)).lineLimit(1).truncationMode(.middle) }
                    } label: {
                        Text("About \(bytes(e.bytes)) would be freed · \(e.items.count) items")
                            .font(.mono(.callout)).foregroundStyle(Color.success)
                    }
                }
            }
        }
    }

    @ViewBuilder private func runButton(_ entry: EstimateEntry) -> some View {
        let e = estimates[entry.id]
        if let e, let action = entry.action(e) {
            Button("Run…") { model.perform(action, card: entry.id) }.disabled(e.isEmpty)
        } else if !runsHere(entry) {
            Button("Open in Terminal") { model.perform(openInTerminal(entry.command), card: entry.id) }
        } else {
            Button("Run…") {}.disabled(true).help("Estimate first to see what will be removed")
        }
    }

    /// "Clear all" reports at the top of the list, under its own id.
    private var batchCard: String { "all-" + symbol }

    private var isRunningAny: Bool { entries.contains { model.runs.running.contains($0.id) } }

    /// False for cleanups that only run in Terminal, where Mole asks what to remove.
    private func runsHere(_ entry: EstimateEntry) -> Bool {
        entry.action(Estimate(bytes: 0, items: [], message: "")) != nil
    }

    /// Estimates whatever isn't estimated yet, then opens one confirmation for everything found.
    private func clearAll() async {
        let runnable = entries.filter(runsHere)
        for entry in runnable where estimates[entry.id] == nil { await estimate(entry) }
        let cleanups = runnable.compactMap { entry in
            estimates[entry.id].flatMap { e in entry.action(e).map { (id: entry.id, action: $0, estimate: e) } }
        }
        // Another sheet may have opened, or a cleanup started, while estimating.
        guard model.flow == nil, !isRunningAny, let batch = Action.batch(title: String(localized: "Clear all"), cleanups.map { ($0.action, $0.estimate) }) else { return }
        model.perform(batch, card: batchCard, including: Set(cleanups.filter { !$0.estimate.isEmpty }.map(\.id)))
    }

    private func estimate(_ entry: EstimateEntry) async {
        guard let measure = entry.estimate else { return }
        guard !model.runs.running.contains(entry.id) else { return } // "Estimate all" may reach it mid-run
        model.runs.clear(entry.id)
        model.runs.clear(batchCard)
        busy.insert(entry.id)
        defer { busy.remove(entry.id) }
        do {
            estimates[entry.id] = try await measure(model.console)
            errors[entry.id] = nil
        } catch is CancellationError {
        } catch {
            errors[entry.id] = "\(error)"
        }
    }
}

/// A background run on its card: progress with Stop, then how it ended.
private struct RunStatus: View {
    let flow: ActionFlow
    let stop: () -> Void

    var body: some View {
        switch flow.phase {
        case .finished(let summary):
            Label(summary, systemImage: "checkmark.circle.fill").foregroundStyle(Color.success)
        case .failed(let message):
            Label(message, systemImage: "xmark.octagon.fill").foregroundStyle(Color.danger)
        case .cancelled:
            Label("Cancelled.", systemImage: "stop.circle").foregroundStyle(Color.warning)
        case .ready, .previewing, .confirm, .running:
            HStack {
                ProgressView().controlSize(.small)
                Text("Running… see live output in the Console.").foregroundStyle(.secondary)
                Button("Stop", role: .cancel, action: stop).controlSize(.small)
            }
        }
    }
}

/// Opens Terminal running `command`, for tools that need a real terminal (Mole's installer picker).
func openInTerminal(_ command: Command) -> Action {
    let script = "tell application \"Terminal\" to do script \"\(command.display)\""
    return Action(title: String(localized: "Open in Terminal"),
                  command: Command("osascript", "-e", script, "-e", "tell application \"Terminal\" to activate")) { _, _ in
        String(localized: "Opened in Terminal.")
    }
}

/// Live system health from `mo status --watch`, only while visible.
struct HealthPanel: View {
    @Environment(AppModel.self) private var model
    @State private var health: SystemHealth?

    var body: some View {
        GroupBox {
            if let h = health {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(h.score)").font(.system(size: 34, weight: .semibold, design: .monospaced))
                            .foregroundStyle(healthColor(h.score))
                        VStack(alignment: .leading) {
                            Text(h.message)
                            Text("\(h.model) · up \(h.uptime)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Gauge(label: "CPU", percent: h.cpuUsage, detail: "\(Int(h.cpuUsage.rounded()))%")
                    Gauge(label: "Memory", percent: h.memoryUsedPercent,
                          detail: "\(Int(h.memoryUsedPercent.rounded()))% · \(pressureLabel(h.memoryPressure))")
                    if let used = h.diskUsed, let total = h.diskTotal, let pct = h.diskUsedPercent {
                        Gauge(label: "Disk", percent: pct,
                              detail: String(localized: "\(bytes(total - used)) free of \(bytes(total))"))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        } label: { Label("System health", systemImage: "heart.text.square") }
        .task {
            do { for try await h in Mole.watch(console: model.console) { health = h } } catch {}
        }
    }
}

struct Gauge: View {
    let label: LocalizedStringKey
    let percent: Double
    let detail: String

    var body: some View {
        HStack {
            Text(label).frame(width: 64, alignment: .leading)
            ProgressView(value: min(max(percent, 0), 100), total: 100)
                .tint(percent >= 85 ? Color.warning : Color.clay)
            Text(detail).font(.mono(.callout)).foregroundStyle(.secondary).frame(minWidth: 180, alignment: .trailing)
        }
    }
}

/// `mo analyze`: machine-wide overview, then drill into a folder.
private struct DiskMapView: View {
    @Environment(AppModel.self) private var model
    @State private var trail: [DiskMap] = []
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    if trail.count > 1 {
                        Button { trail.removeLast() } label: { Label("Back", systemImage: "chevron.left") }
                            .buttonStyle(.borderless)
                    }
                    Text(trail.last.map { $0.path == "/" ? String(localized: "Whole Mac") : $0.path } ?? String(localized: "Where did my space go?"))
                        .font(.mono(.callout)).lineLimit(1).truncationMode(.head)
                    Spacer()
                    ProgressView().controlSize(.small).opacity(loading ? 1 : 0)
                    Button(trail.isEmpty ? "Analyze disk" : "Rescan") { Task { await scan(trail.last?.path, replace: true) } }
                        .disabled(loading)
                }
                if trail.isEmpty && !loading {
                    Text("Scans with `mo analyze`, about 30 s for the whole Mac.").font(.callout).foregroundStyle(.secondary)
                }
                if let error { Label(error, systemImage: "xmark.octagon").foregroundStyle(Color.danger) }
                if let map = trail.last {
                    if map.partial {
                        Text("Partial scan: some folders could not be read (Full Disk Access may be needed).")
                            .font(.caption).foregroundStyle(Color.warning)
                    }
                    let largest = max(map.entries.first?.size ?? 1, 1)
                    ForEach(map.entries) { e in
                        Button { if e.isDirectory { Task { await scan(e.path, replace: false) } } } label: {
                            HStack {
                                Image(systemName: e.isDirectory ? "folder" : "doc").foregroundStyle(.secondary).frame(width: 18)
                                Text(e.name).lineLimit(1).frame(width: 200, alignment: .leading)
                                GeometryReader { geo in
                                    RoundedRectangle(cornerRadius: 3).fill(Color.clay.opacity(0.75))
                                        .frame(width: max(2, geo.size.width * CGFloat(e.size) / CGFloat(largest)))
                                }
                                .frame(height: 10)
                                Text(bytes(e.size)).font(.mono(.callout)).frame(width: 90, alignment: .trailing)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(loading || !e.isDirectory)
                    }
                    if !map.largeFiles.isEmpty {
                        Text("Large files").font(.headline).padding(.top, 6)
                        ForEach(map.largeFiles.prefix(10)) { f in
                            HStack {
                                Text(f.path).font(.mono(.caption)).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(bytes(f.size)).font(.mono(.callout))
                            }
                        }
                    }
                }
            }
        } label: { Label("Disk map", systemImage: "chart.bar.xaxis") }
    }

    private func scan(_ path: String?, replace: Bool) async {
        loading = true
        defer { loading = false }
        do {
            let map = try await Mole.loadDiskMap(console: model.console, path: path)
            if replace, !trail.isEmpty { trail[trail.count - 1] = map } else { trail.append(map) }
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = "\(error)"
        }
    }
}

func bytes(_ n: Int64) -> String { formatBytes(n) }

/// Mole's health score: green from 75, yellow from 50, red below.
func healthColor(_ score: Int) -> Color { score >= 75 ? .success : score >= 50 ? .warning : .danger }

/// The real (non-preview) commands of every cleanup, to pick them out of the shared history.
private let cleanupCommands = Set(MoleTask.all.compactMap { $0.action?.command.display } + CleanupTarget.all.map(\.command.display))

/// Past cleanups from the shared history.
private struct CleanupHistory: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let runs = model.history.records.filter { cleanupCommands.contains($0.command) }.suffix(8).reversed()
        if !runs.isEmpty {
            GroupBox {
                ForEach(Array(runs)) { r in
                    HStack {
                        Text(r.summary).foregroundStyle(r.exitCode == 0 ? Color.primary : Color.danger)
                        Spacer()
                        Text(r.started, format: .dateTime.day().month().hour().minute()).foregroundStyle(.secondary)
                    }
                    .font(.callout)
                }
            } label: { Label("Recent cleanups", systemImage: "clock.arrow.circlepath") }
        }
    }
}
