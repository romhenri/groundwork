import Foundation
import Testing
import GroundworkCore

private let wipe = Command("tool", "wipe")
private let dryRun = Command("tool", "wipe", "--dry-run")

/// A destructive action whose dry-run lists one item per line.
private let destructive = Action(
    title: "Wipe",
    command: wipe,
    preview: PreviewStep(command: dryRun) { out in
        let items = out.stdout.split(separator: "\n").map(String.init)
        return Preview(items: items, message: "This removes \(items.count) items. Run?")
    },
    summarize: { _, _ in "Wiped." }
)

@MainActor private func makeFlow(_ action: Action = destructive, runner: FakeRunner) -> (ActionFlow, History) {
    let history = History(file: FileManager.default.temporaryDirectory.appendingPathComponent("gw-\(UUID()).json"))
    return (ActionFlow(action, console: Console(runner: runner), history: history), history)
}

@MainActor @Test func destructiveActionStopsAtConfirmationAfterPreview() async {
    let runner = FakeRunner([dryRun: .init(stdout: "a\nb\n"), wipe: .init()])
    let (flow, _) = makeFlow(runner: runner)
    await flow.start()
    #expect(flow.phase == .confirm(Preview(items: ["a", "b"], message: "This removes 2 items. Run?")))
    #expect(runner.executed == [dryRun])
}

@MainActor @Test func decliningRunsNothingDestructive() async {
    let runner = FakeRunner([dryRun: .init(stdout: "a\n"), wipe: .init()])
    let (flow, history) = makeFlow(runner: runner)
    await flow.start()
    flow.decline()
    await flow.confirm() // too late: no longer awaiting confirmation
    #expect(flow.phase == .cancelled)
    #expect(!runner.executed.contains(wipe))
    #expect(history.records.map(\.command) == [dryRun.display]) // only the preview ran
}

@MainActor @Test func confirmWithoutPreviewRunsNothing() async {
    let runner = FakeRunner([dryRun: .init(stdout: "a\n"), wipe: .init()])
    let (flow, _) = makeFlow(runner: runner)
    await flow.confirm()
    #expect(runner.executed.isEmpty)
}

@MainActor @Test func confirmedRunFinishesWithSummaryAndHistory() async {
    let runner = FakeRunner([dryRun: .init(stdout: "a\n"), wipe: .init(stdout: "gone\n")])
    let (flow, history) = makeFlow(runner: runner)
    await flow.start()
    await flow.confirm()
    #expect(flow.phase == .finished("Wiped."))
    // The shown command is exactly what ran.
    #expect(runner.executed.last == wipe)
    #expect(history.records.map(\.command) == [dryRun.display, wipe.display])
    #expect(history.records.last?.output == "gone\n")
    #expect(history.records.last?.exitCode == 0)
}

@MainActor @Test func emptyPreviewFinishesWithoutAsking() async {
    let runner = FakeRunner([dryRun: .init(stdout: ""), wipe: .init()])
    let (flow, _) = makeFlow(runner: runner)
    await flow.start()
    #expect(flow.phase == .finished("Nothing to clean up."))
    #expect(runner.executed == [dryRun])
}

@MainActor @Test func nonDestructiveActionRunsOnStart() async {
    let list = Command("tool", "list")
    let runner = FakeRunner([list: .init(stdout: "x\n")])
    let action = Action(title: "List", command: list, summarize: { _, _ in "Listed." })
    let (flow, _) = makeFlow(action, runner: runner)
    await flow.start()
    #expect(flow.phase == .finished("Listed."))
}

@MainActor @Test func failureNamesCommandAndExitCode() async {
    let runner = FakeRunner([dryRun: .init(stdout: "a\n"), wipe: .init(stderr: "boom\n", exitCode: 1)])
    let (flow, history) = makeFlow(runner: runner)
    await flow.start()
    await flow.confirm()
    #expect(flow.phase == .failed("`tool wipe` exited with code 1. See output in Console."))
    #expect(history.records.last?.exitCode == 1)
}
