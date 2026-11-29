import Foundation
import Observation

/// Every command Groundwork runs goes through here, so its live output shows in the Console panel.
@MainActor @Observable
public final class Console {
    public enum State: Sendable, Equatable { case running, exited(Int32), failed(String), cancelled }

    public struct Line: Sendable, Equatable, Identifiable {
        public let id: Int
        public let text: String
        public let isError: Bool
    }

    public struct Session: Identifiable, Sendable {
        public let id = UUID()
        public let command: Command
        public let started = Date()
        public var lines: [Line] = []
        public var state = State.running
        public var finished: Date?
        public var text: String { lines.map(\.text).joined(separator: "\n") }
        public var duration: TimeInterval { (finished ?? Date()).timeIntervalSince(started) }
    }

    /// ponytail: keeps the last 2000 lines per session, enough for a live view; full output of
    /// actions is kept in history.
    public static let maxLines = 2000

    public let runner: any CLIRunner
    public private(set) var sessions: [Session] = []
    private var tasks: [UUID: Task<Collected, Error>] = [:]

    public init(runner: any CLIRunner) { self.runner = runner }

    public var isRunning: Bool { !tasks.isEmpty }

    /// Runs and streams into a new session. Returns the collected output; `exitCode` is nil when cancelled.
    /// `quiet` is for data queries (JSON for Groundwork to parse): the session shows the command, stderr and a
    /// line count instead of streaming thousands of lines through the UI.
    @discardableResult
    public func run(_ command: Command, quiet: Bool = false) async throws -> Collected {
        let session = Session(command: command)
        let id = session.id
        sessions.append(session)
        let runner = runner
        let task = quiet ? Task { @MainActor [weak self] in
            let out = try await runner.collect(command)
            let errors = out.stderr.split(separator: "\n", omittingEmptySubsequences: false).dropLast()
            for (n, line) in errors.enumerated() { self?.append(id, Line(id: n, text: String(line), isError: true)) }
            let count = out.stdout.reduce(0) { $1 == "\n" ? $0 + 1 : $0 }
            if out.exitCode != nil {
                self?.append(id, Line(id: errors.count, text: "(\(count) lines of output parsed by Groundwork)", isError: false))
            }
            return out
        } : Task { @MainActor [weak self] in
            var out = Collected()
            var n = 0
            for try await event in runner.run(command) {
                switch event {
                case .stdout(let s): out.stdout += s + "\n"; self?.append(id, Line(id: n, text: s, isError: false))
                case .stderr(let s): out.stderr += s + "\n"; self?.append(id, Line(id: n, text: s, isError: true))
                case .exit(let code): out.exitCode = code
                }
                n += 1
            }
            return out
        }
        tasks[id] = task
        defer { tasks[id] = nil }
        do {
            let out = try await task.value
            finish(id, out.exitCode.map(State.exited) ?? .cancelled)
            return out
        } catch {
            finish(id, .failed("\(error)"))
            throw error
        }
    }

    public func cancel(_ id: UUID) { tasks[id]?.cancel() }
    public func cancelAll() { tasks.values.forEach { $0.cancel() } }
    public func clear() { sessions.removeAll { $0.state != .running } }

    private func append(_ id: UUID, _ line: Line) {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[i].lines.append(line)
        if sessions[i].lines.count > Self.maxLines { sessions[i].lines.removeFirst(sessions[i].lines.count - Self.maxLines) }
    }

    private func finish(_ id: UUID, _ state: State) {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[i].state = state
        sessions[i].finished = Date()
    }
}
