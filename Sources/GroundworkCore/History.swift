import Foundation
import Observation

public struct RunRecord: Codable, Sendable, Equatable, Identifiable {
    public var id = UUID()
    public let title: String
    public let command: String
    public let started: Date
    public let duration: TimeInterval
    public let exitCode: Int32?
    public let summary: String
    public let output: String

    public init(title: String, command: String, started: Date, duration: TimeInterval, exitCode: Int32?,
                summary: String, output: String) {
        self.title = title
        self.command = command
        self.started = started
        self.duration = duration
        self.exitCode = exitCode
        self.summary = summary
        self.output = output
    }
}

/// Every executed action, newest last, persisted as JSON so it survives relaunch.
@MainActor @Observable
public final class History {
    /// ponytail: keeps the last 500 runs in one JSON file; move to per-run files if output gets large.
    public static let limit = 500
    public static var defaultFile: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Groundwork/history.json")
    }

    public private(set) var records: [RunRecord] = []
    private let file: URL

    public init(file: URL = History.defaultFile) {
        self.file = file
        if let data = try? Data(contentsOf: file) { records = (try? JSONDecoder().decode([RunRecord].self, from: data)) ?? [] }
    }

    public func append(_ record: RunRecord) {
        records.append(record)
        if records.count > Self.limit { records.removeFirst(records.count - Self.limit) }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(records).write(to: file, options: .atomic)
        } catch {
            print("Groundwork: could not save history: \(error)")
        }
    }
}
