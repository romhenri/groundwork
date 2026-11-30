import Foundation

public struct SystemHealth: Equatable, Sendable {
    public let score: Int
    public let message: String
    public let cpuUsage: Double
    public let memoryUsedPercent: Double
    public let memoryPressure: String
    public let memoryUsed: Int64
    public let memoryTotal: Int64
    public let diskUsed: Int64?
    public let diskTotal: Int64?
    public let diskUsedPercent: Double?
    public let model: String
    public let uptime: String
}

public struct DiskEntry: Identifiable, Equatable, Sendable {
    public let name: String
    public let path: String
    public let size: Int64
    public let isDirectory: Bool
    public var id: String { path }
}

public struct DiskMap: Equatable, Sendable {
    public let path: String
    public let totalSize: Int64
    /// Largest first.
    public let entries: [DiskEntry]
    public let largeFiles: [DiskEntry]
    /// Mole could not read everything (no Full Disk Access, or a folder is protected).
    public let partial: Bool
}

/// Mole adapter. Mole is GPL-3.0 and never bundled: Groundwork calls the user's `mo` as a separate process.
public enum Mole {
    public static let statusCommand = Command("mo", "status", "--json")
    public static let watchCommand = Command("mo", "status", "--watch", "--interval", "2s")

    /// Machine-wide overview when `path` is nil.
    public static func analyze(path: String?) -> Command {
        Command("mo", ["analyze", "--json"] + (path.map { [$0] } ?? []))
    }

    /// One snapshot, for the Overview card (the System tab streams with `watch`).
    @MainActor
    public static func loadStatus(console: Console) async throws -> SystemHealth {
        try parseStatus(try await console.query(statusCommand))
    }

    @MainActor
    public static func loadDiskMap(console: Console, path: String? = nil) async throws -> DiskMap {
        try parseAnalyze(try await console.query(analyze(path: path)))
    }

    /// Live snapshots from `mo status --watch` (newline-delimited JSON). Ends when the consumer stops iterating.
    @MainActor
    public static func watch(console: Console) -> AsyncThrowingStream<SystemHealth, Error> {
        let lines = console.stream(watchCommand)
        return AsyncThrowingStream { c in
            let task = Task {
                do {
                    for try await line in lines {
                        if let health = try? parseStatus(Data(line.utf8)) { c.yield(health) }
                    }
                    c.finish()
                } catch { c.finish(throwing: error) }
            }
            c.onTermination = { _ in task.cancel() }
        }
    }

    public static func parseStatus(_ data: Data) throws -> SystemHealth {
        let s = try JSONDecoder().decode(Status.self, from: data)
        let root = s.disks.first { $0.mount == "/" } ?? s.disks.first
        return SystemHealth(score: s.health_score, message: s.health_score_msg, cpuUsage: s.cpu.usage,
                            memoryUsedPercent: s.memory.used_percent, memoryPressure: s.memory.pressure ?? "",
                            memoryUsed: s.memory.used, memoryTotal: s.memory.total,
                            diskUsed: root?.used, diskTotal: root?.total, diskUsedPercent: root?.used_percent,
                            model: [s.hardware?.model, s.hardware?.cpu_model].compactMap { $0 }.joined(separator: " · "),
                            uptime: s.uptime ?? "")
    }

    public static func parseAnalyze(_ data: Data) throws -> DiskMap {
        let a = try JSONDecoder().decode(Analyze.self, from: data)
        func entry(_ e: Analyze.Entry) -> DiskEntry {
            DiskEntry(name: e.name, path: e.path, size: e.size, isDirectory: e.is_dir ?? false)
        }
        return DiskMap(path: a.path, totalSize: a.total_size ?? a.entries.reduce(0) { $0 + $1.size },
                       entries: a.entries.map(entry).sorted { $0.size > $1.size },
                       largeFiles: (a.large_files ?? []).map(entry).sorted { $0.size > $1.size },
                       partial: a.scan_status != "complete")
    }

    // Only the fields Groundwork reads.
    private struct Status: Decodable {
        struct Hardware: Decodable { let model: String?; let cpu_model: String? }
        struct CPU: Decodable { let usage: Double }
        struct Memory: Decodable { let used: Int64; let total: Int64; let used_percent: Double; let pressure: String? }
        struct Disk: Decodable { let mount: String; let used: Int64; let total: Int64; let used_percent: Double }
        let health_score: Int
        let health_score_msg: String
        let uptime: String?
        let hardware: Hardware?
        let cpu: CPU
        let memory: Memory
        let disks: [Disk]
    }

    private struct Analyze: Decodable {
        struct Entry: Decodable { let name: String; let path: String; let size: Int64; let is_dir: Bool? }
        let scan_status: String
        let path: String
        let entries: [Entry]
        let large_files: [Entry]?
        let total_size: Int64?
    }
}
