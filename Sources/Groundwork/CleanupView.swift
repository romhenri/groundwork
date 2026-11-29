import GroundworkCore
import SwiftUI

struct CleanupView: View {
    @Environment(AppModel.self) private var model

    private var moInstalled: Bool? { model.tools.first { $0.name == "mo" }?.installed }

    var body: some View {
        switch moInstalled {
        case nil: ProgressView()
        case false?:
            ContentUnavailableView("Mole is not installed", systemImage: "externaldrive",
                                   description: Text("Cleanup uses Mole (`mo`). Install it with `brew install mole`."))
        case true?:
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HealthPanel()
                    FreeUpSpace()
                    DiskMapView()
                    CleanupHistory()
                    Text("Cleanup is powered by [Mole](https://github.com/tw93/Mole), run as your installed `mo`.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(16)
            }
        }
    }
}

/// Live system health from `mo status --watch`, only while visible.
private struct HealthPanel: View {
    @Environment(AppModel.self) private var model
    @State private var health: SystemHealth?

    var body: some View {
        GroupBox {
            if let h = health {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(h.score)").font(.system(size: 34, weight: .semibold, design: .monospaced))
                            .foregroundStyle(h.score >= 75 ? Color.success : h.score >= 50 ? Color.warning : Color.danger)
                        VStack(alignment: .leading) {
                            Text(h.message)
                            Text("\(h.model) · up \(h.uptime)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Gauge(label: "CPU", percent: h.cpuUsage, detail: String(format: "%.0f%%", h.cpuUsage))
                    Gauge(label: "Memory", percent: h.memoryUsedPercent,
                          detail: String(format: "%.0f%% · pressure %@", h.memoryUsedPercent, h.memoryPressure))
                    if let used = h.diskUsed, let total = h.diskTotal, let pct = h.diskUsedPercent {
                        Gauge(label: "Disk", percent: pct,
                              detail: "\(bytes(total - used)) free of \(bytes(total))")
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
    let label: String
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
                    Text(trail.last.map { $0.path == "/" ? "Whole Mac" : $0.path } ?? "Where did my space go?")
                        .font(.mono(.callout)).lineLimit(1).truncationMode(.head)
                    Spacer()
                    if loading { ProgressView().controlSize(.small) }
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

func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

/// What `mo clean` would recover per category, plus the clean / purge / installer actions.
private struct FreeUpSpace: View {
    @Environment(AppModel.self) private var model
    @State private var categories: [CleanupCategory]?
    @State private var installers: String??
    @State private var checking = false

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button("Clean caches and logs…") { model.perform(Mole.clean) }
                    Button("Purge project artifacts…") { model.perform(Mole.purge) }
                    Spacer()
                    if checking { ProgressView().controlSize(.small) }
                    Button("Check what can be freed") { Task { await check() } }.disabled(checking)
                }
                if let categories {
                    if categories.isEmpty {
                        Text("Nothing to clean.").foregroundStyle(.secondary)
                    } else {
                        let total = categories.reduce(0) { $0 + $1.bytes }
                        Text("\(bytes(total)) can be freed.").font(.headline)
                        ForEach(categories) { c in
                            HStack {
                                Text(c.name).frame(width: 200, alignment: .leading)
                                GeometryReader { geo in
                                    RoundedRectangle(cornerRadius: 3).fill(Color.success.opacity(0.7))
                                        .frame(width: max(2, geo.size.width * CGFloat(c.bytes) / CGFloat(max(categories[0].bytes, 1))))
                                }
                                .frame(height: 10)
                                Text(bytes(c.bytes)).font(.mono(.callout)).frame(width: 90, alignment: .trailing)
                            }
                        }
                    }
                }
                if let installers {
                    Divider()
                    if let summary = installers {
                        Text("\(summary). Mole picks installers interactively, so run this in Terminal:")
                        CommandBox(command: Mole.installerCommand)
                    } else {
                        Text("No installer files to clean.").foregroundStyle(.secondary)
                    }
                }
            }
        } label: { Label("Free up space", systemImage: "sparkles") }
    }

    private func check() async {
        checking = true
        defer { checking = false }
        if let out = try? await model.console.run(Mole.clean.preview!.command!), out.exitCode == 0 {
            categories = Mole.categories(fromCleanPreview: out.stdout)
        }
        if let out = try? await model.console.run(Mole.installerPreview), out.exitCode == 0 {
            installers = .some(Mole.installerSummary(out.stdout))
        }
    }
}

/// Past Mole runs from the shared history.
private struct CleanupHistory: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let runs = model.history.records.filter { $0.command.hasPrefix("mo ") }.suffix(8).reversed()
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
