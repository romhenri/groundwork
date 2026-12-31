import Foundation
import Observation

/// Actions that keep running after their sheet closes, by the id of the card that shows their progress and result.
/// Holds the last run of each card, so it survives switching pages.
@MainActor @Observable
public final class BackgroundRuns {
    private var flows: [String: ActionFlow] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]

    public init() {}

    /// Cards with a run in progress.
    public var running: Set<String> { Set(tasks.keys) }

    /// The card's current or last run.
    public func flow(_ card: String) -> ActionFlow? { flows[card] }

    /// Runs an approved flow (see `ActionFlow.run()`). Ignored while the card already has a run in progress.
    @discardableResult
    public func start(_ flow: ActionFlow, card: String) -> Task<Void, Never>? {
        guard tasks[card] == nil else { return nil }
        flows[card] = flow
        let task = Task {
            await flow.run()
            tasks[card] = nil
        }
        tasks[card] = task
        return task
    }

    /// Stops this card's run only.
    public func stop(_ card: String) { tasks[card]?.cancel() }

    /// Forgets a finished run's result; a run in progress stays.
    public func clear(_ card: String) {
        if tasks[card] == nil { flows[card] = nil }
    }
}
