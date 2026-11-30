import Foundation

/// Memory used by one program: an app with all its helper processes, or a single command-line tool.
public struct ProcessGroup: Identifiable, Equatable, Sendable {
    public let name: String
    public let bytes: Int64
    public let pids: [Int32]
    public var id: String { name }
}

/// What is using RAM, from `ps` sorted by memory (`-m`), with the full executable path in `comm`.
public enum Processes {
    public static let command = Command("ps", "-axm", "-o", "pid=,rss=,comm=")

    @MainActor
    public static func load(console: Console) async throws -> [ProcessGroup] {
        parse(String(decoding: try await console.query(command), as: UTF8.self))
    }

    /// Lines are "PID RSS(KB) /full/path"; programs are grouped by their outermost `.app`, else by file name.
    public static func parse(_ text: String) -> [ProcessGroup] {
        var order: [String] = []
        var groups: [String: (bytes: Int64, pids: [Int32])] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, let pid = Int32(parts[0]), let kb = Int64(parts[1]) else { continue }
            let name = programName(String(parts[2]))
            if groups[name] == nil { order.append(name) }
            groups[name, default: (0, [])].bytes += kb * 1024
            groups[name, default: (0, [])].pids.append(pid)
        }
        return order.map { ProcessGroup(name: $0, bytes: groups[$0]!.bytes, pids: groups[$0]!.pids) }
            .sorted { $0.bytes > $1.bytes }
    }

    /// "/Applications/Google Chrome.app/…/Helper.app/…" -> "Google Chrome"; "/usr/bin/claude" -> "claude".
    static func programName(_ path: String) -> String {
        if let app = path.split(separator: "/").first(where: { $0.hasSuffix(".app") }) { return String(app.dropLast(4)) }
        return path.split(separator: "/").last.map(String.init) ?? path
    }
}
