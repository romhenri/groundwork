import Foundation
import Observation

/// What a destructive action would do, from its dry-run. No items means nothing to do.
public struct Preview: Sendable, Equatable {
    public var items: [String]
    /// Confirmation copy stating the concrete effect, e.g. "This removes 214 items (6.2 GB). Run?"
    public var message: String
    public init(items: [String], message: String) {
        self.items = items
        self.message = message
    }
}

/// How to preview a destructive action: a dry-run command if the CLI has one (nil for actions like
/// uninstall or kill, whose preview is built from what is already known).
public struct PreviewStep: Sendable {
    public let command: Command?
    public let build: @Sendable (Collected) -> Preview
    public init(command: Command?, build: @escaping @Sendable (Collected) -> Preview) {
        self.command = command
        self.build = build
    }
}

public struct Action: Sendable {
    public let title: String
    public let command: Command
    /// Present exactly when the action deletes something; it then always previews and confirms.
    public let preview: PreviewStep?
    public let summarize: @Sendable (Collected, TimeInterval) -> String
    /// For a batch (see `Action.batch`): what runs, in order, after one confirmation. Empty for a single command.
    public private(set) var steps: [Action] = []

    public init(title: String, command: Command, preview: PreviewStep? = nil,
                summarize: @escaping @Sendable (Collected, TimeInterval) -> String) {
        self.title = title
        self.command = command
        self.preview = preview
        self.summarize = summarize
    }

    public var isDestructive: Bool { preview != nil }
    /// Everything that runs for real.
    public var commands: [Command] { steps.isEmpty ? [command] : steps.map(\.command) }

    /// Several cleanups behind one confirmation that lists what all of them remove.
    /// Leaves out those with nothing to clean; nil when none is left.
    public static func batch(title: String, _ cleanups: [(action: Action, estimate: Estimate)]) -> Action? {
        let cleanups = cleanups.filter { !$0.estimate.isEmpty }
        guard let first = cleanups.first else { return nil }
        let items = cleanups.flatMap { c in
            // The preview needs items; a cleanup that only knows its size still gets a line.
            c.estimate.items.isEmpty ? ["\(c.action.title): \(formatBytes(c.estimate.bytes))"] : c.estimate.items.map { "\(c.action.title): \($0)" }
        }
        let total = formatBytes(cleanups.reduce(0) { $0 + $1.estimate.bytes })
        let message = String(localized: "This runs \(String(cleanups.count)) cleanups and frees about \(total). Run?")
        var batch = Action(title: title, command: first.action.command,
                           preview: PreviewStep(command: nil) { _ in Preview(items: items, message: message) },
                           summarize: { _, d in String(localized: "\(String(cleanups.count)) cleanups finished in \(formatDuration(d)).") })
        batch.steps = cleanups.map(\.action)
        return batch
    }
}

/// The one path every action takes: show command, preview + confirm if destructive, run, summarize, record.
/// The real command is only executed from `start()` for non-destructive actions or from `confirm()` while a
/// preview is awaiting confirmation, so a destructive action can never run unseen.
@MainActor @Observable
public final class ActionFlow: Identifiable {
    public enum Phase: Equatable {
        case ready, previewing, confirm(Preview), running, finished(String), failed(String), cancelled
    }

    public let action: Action
    public private(set) var phase = Phase.ready
    /// What the real command printed, once it has ended.
    public private(set) var output = ""
    private let console: Console
    private let history: History

    public init(_ action: Action, console: Console, history: History) {
        self.action = action
        self.console = console
        self.history = history
    }

    public var isDone: Bool {
        switch phase {
        case .finished, .failed, .cancelled: true
        default: false
        }
    }

    public func start() async {
        guard phase == .ready else { return }
        guard let step = action.preview else { return await execute() }
        var out = Collected()
        if let command = step.command {
            phase = .previewing
            let started = Date()
            guard let result = await runOrFail(command) else { return }
            out = result
            let preview = step.build(out)
            record(command, started: started, out: out, summary: preview.items.isEmpty ? String(localized: "Nothing to clean up.") : preview.message)
        }
        let preview = step.build(out)
        phase = preview.items.isEmpty ? .finished(String(localized: "Nothing to clean up.")) : .confirm(preview)
    }

    public func confirm() async {
        guard case .confirm = phase else { return }
        await execute()
    }

    /// Runs the real command once nothing is left to ask: a non-destructive action, or a confirmed preview.
    /// Does nothing for a destructive action that hasn't been previewed.
    public func run() async {
        if phase == .ready, !action.isDestructive { await start() } else { await confirm() }
    }

    public func decline() {
        if case .confirm = phase { phase = .cancelled }
    }

    private func execute() async {
        phase = .running
        guard action.steps.isEmpty else { return await executeSteps() }
        let started = Date()
        guard let out = await runOrFail(action.command) else { return }
        let summary = action.summarize(out, Date().timeIntervalSince(started))
        phase = .finished(summary)
        record(action.command, started: started, out: out, summary: summary)
    }

    /// Runs a batch in order, each step with its own history record. A failed step doesn't hold back the rest
    /// (Docker may simply be off); cancelling stops the whole batch.
    private func executeSteps() async {
        let batchStarted = Date()
        var failures: [String] = []
        for step in action.steps {
            phase = .running
            if Task.isCancelled { phase = .cancelled; return }
            let started = Date()
            if let out = await runOrFail(step.command, title: step.title) {
                record(step.command, title: step.title, started: started, out: out,
                       summary: step.summarize(out, Date().timeIntervalSince(started)))
            } else if case .failed(let message) = phase {
                failures.append(message)
            } else {
                return // cancelled
            }
        }
        phase = failures.isEmpty
            ? .finished(action.summarize(Collected(exitCode: 0), Date().timeIntervalSince(batchStarted)))
            : .failed(([String(localized: "\(String(failures.count)) of \(String(action.steps.count)) cleanups failed; the others finished.")] + failures)
                .joined(separator: "\n"))
    }

    private func record(_ command: Command, title: String? = nil, started: Date, out: Collected, summary: String) {
        history.append(RunRecord(title: title ?? action.title, command: command.display, started: started,
                                 duration: Date().timeIntervalSince(started), exitCode: out.exitCode, summary: summary,
                                 output: out.stdout + out.stderr))
    }

    /// Runs through the Console. Moves to `.failed` / `.cancelled` and returns nil unless it exited 0.
    private func runOrFail(_ command: Command, title: String? = nil) async -> Collected? {
        let started = Date()
        do {
            let out = try await console.run(command)
            if command == action.command { output = out.stdout + out.stderr }
            guard let code = out.exitCode else { phase = .cancelled; return nil }
            if code == 0 { return out }
            phase = .failed(String(localized: "`\(command.display)` exited with code \(String(code)). See output in Console."))
            record(command, title: title, started: started, out: out, summary: String(localized: "Exited with code \(String(code))."))
        } catch CLIError.notFound(let name) {
            phase = .failed(String(localized: "\(name) is not installed."))
        } catch {
            phase = .failed(String(localized: "`\(command.display)` failed: \(String(describing: error))"))
        }
        return nil
    }
}
