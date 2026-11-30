import Foundation
import Observation

/// Keeps the Mac awake with `caffeinate` (display and idle sleep), for a time or until a process exits.
/// The child process lives exactly as long as the run: stopping, replacing or quitting terminates it.
@MainActor @Observable
public final class KeepAwake {
    public enum State: Equatable, Sendable {
        case off
        case until(Date)
        case whileRunning(pid: Int32)
        /// No time limit: stays on until turned off or the app quits.
        case untilStopped
    }

    public private(set) var state = State.off
    /// The running `caffeinate` command, shown to the user.
    public private(set) var command: Command?
    private let console: Console
    private var current: Task<Void, Never>?

    public init(console: Console) { self.console = console }

    public func run(for seconds: Int) async {
        await run(Command("caffeinate", "-di", "-t", "\(seconds)"), .until(Date().addingTimeInterval(TimeInterval(seconds))))
    }

    public func runUntilStopped() async {
        await run(Command("caffeinate", "-di"), .untilStopped)
    }

    public func run(untilPID pid: Int32) async {
        await run(Command("caffeinate", "-di", "-w", "\(pid)"), .whileRunning(pid: pid))
    }

    public func stop() {
        current?.cancel()
        current = nil
        state = .off
        command = nil
    }

    private func run(_ command: Command, _ active: State) async {
        stop()
        state = active
        self.command = command
        let console = console
        let task = Task { _ = try? await console.run(command, background: true) }
        current = task
        await task.value
        // Only the run that is still current may switch Keep Awake off.
        if current == task {
            current = nil
            state = .off
            self.command = nil
        }
    }
}
