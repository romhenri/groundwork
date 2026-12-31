import Foundation
import Observation

/// Actions that keep running after their sheet closes, by the id of the card that shows their progress and result.
/// Holds the last run of each card, so it survives switching pages.
@MainActor @Observable
public final class BackgroundRuns {
    private var flows: [String: ActionFlow] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]
    /// For a batch in progress: the other cards whose commands it runs.
    private var included: [String: Set<String>] = [:]

    public init() {}

    /// Cards with a run in progress, counting every card a running batch includes.
    public var running: Set<String> { included.values.reduce(Set(tasks.keys)) { $0.union($1) } }

    /// The card's current or last run.
    public func flow(_ card: String) -> ActionFlow? { flows[card] }

    /// Runs an approved flow (see `ActionFlow.run()`). Ignored while the card, or any
    /// card in `including`, already has a run in progress. `including` is for a batch that runs other cards' commands.
    @discardableResult
    public func start(_ flow: ActionFlow, card: String, including: Set<String> = []) -> Task<Void, Never>? {
        guard running.isDisjoint(with: including.union([card])) else { return nil }
        for other in including { flows[other] = nil } // their last results are out of date now
        included[card] = including
        flows[card] = flow
        let task = Task {
            await flow.run()
            tasks[card] = nil
            included[card] = nil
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
