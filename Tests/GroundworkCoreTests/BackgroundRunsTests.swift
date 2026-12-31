import Foundation
import Testing
import GroundworkCore

private let wipe = Command("tool", "wipe")
private let list = Command("tool", "list")

private let destructive = Action(
    title: "Wipe", command: wipe,
    preview: PreviewStep(command: nil) { _ in Preview(items: ["a"], message: "This removes 1 item. Run?") },
    summarize: { _, _ in "Wiped." }
)
private let harmless = Action(title: "List", command: list, summarize: { _, _ in "Listed." })

@MainActor private func makeFlow(_ action: Action, runner: FakeRunner) -> ActionFlow {
    let history = History(file: FileManager.default.temporaryDirectory.appendingPathComponent("gw-\(UUID()).json"))
    return ActionFlow(action, console: Console(runner: runner), history: history)
}

@MainActor @Test func confirmedFlowRunsInBackgroundAndKeepsItsResult() async {
    let runs = BackgroundRuns()
    let flow = makeFlow(destructive, runner: FakeRunner([wipe: .init()]))
    await flow.start()
    let task = runs.start(flow, card: "wipe")
    #expect(runs.running == ["wipe"])
    await task?.value
    #expect(runs.running.isEmpty)
    #expect(runs.flow("wipe")?.phase == .finished("Wiped."))
    runs.clear("wipe")
    #expect(runs.flow("wipe") == nil)
}

@MainActor @Test func unconfirmedDestructiveFlowNeverRunsInBackground() async {
    let runner = FakeRunner([wipe: .init()])
    let runs = BackgroundRuns()
    let flow = makeFlow(destructive, runner: runner)
    await runs.start(flow, card: "wipe")?.value
    #expect(runner.executed.isEmpty)
    #expect(flow.phase == .ready)
}

@MainActor @Test func stoppingOneCardLeavesOthersRunning() async {
    let runner = FakeRunner([wipe: .init(hangs: true), list: .init(hangs: true)])
    let runs = BackgroundRuns()
    let flow = makeFlow(destructive, runner: runner)
    await flow.start()
    let first = runs.start(flow, card: "wipe")
    let second = runs.start(makeFlow(harmless, runner: runner), card: "list")
    // A card runs one thing at a time, and a run in progress can't be cleared away.
    #expect(runs.start(makeFlow(harmless, runner: runner), card: "list") == nil)
    runs.clear("list")
    #expect(runs.flow("list") != nil)
    runs.stop("wipe")
    await first?.value
    #expect(flow.phase == .cancelled)
    #expect(runs.running == ["list"])
    runs.stop("list")
    await second?.value
    #expect(runs.running.isEmpty)
}

@MainActor @Test func aBatchKeepsTheCardsItIncludesBusy() async {
    let runner = FakeRunner([wipe: .init(), list: .init(hangs: true)])
    let runs = BackgroundRuns()
    let single = makeFlow(destructive, runner: runner)
    await single.start()
    await runs.start(single, card: "wipe")?.value

    let batch = runs.start(makeFlow(harmless, runner: runner), card: "all", including: ["wipe", "other"])
    #expect(runs.running == ["all", "wipe", "other"])
    #expect(runs.flow("wipe") == nil) // the earlier result is out of date
    #expect(runs.start(makeFlow(harmless, runner: runner), card: "wipe") == nil)
    runs.stop("all")
    await batch?.value
    #expect(runs.running.isEmpty)

    // Nor does a batch start over a card that is already running.
    let running = runs.start(makeFlow(harmless, runner: runner), card: "wipe")
    #expect(runs.start(makeFlow(harmless, runner: runner), card: "all", including: ["wipe"]) == nil)
    runs.stop("wipe")
    await running?.value
}
