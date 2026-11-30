import Foundation
import Testing
import GroundworkCore

/// Waits (up to a second) for work that hops through several tasks before reaching the runner.
@MainActor private func eventually(_ condition: () -> Bool) async {
    for _ in 0..<100 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
}

@MainActor @Test func keepsAwakeForADurationUntilStopped() async {
    let command = Command("caffeinate", "-di", "-t", "1800")
    let runner = FakeRunner([command: .init(hangs: true)])
    let awake = KeepAwake(console: Console(runner: runner))
    let run = Task { await awake.run(for: 1800) }
    await eventually { runner.executed == [command] }
    guard case .until(let end) = awake.state else { Issue.record("expected active, got \(awake.state)"); return }
    #expect(abs(end.timeIntervalSinceNow - 1800) < 5)
    #expect(runner.executed == [command])
    awake.stop()
    await run.value
    #expect(awake.state == .off)
}

@MainActor @Test func keepsAwakeUntilAProcessExits() async {
    let command = Command("caffeinate", "-di", "-w", "4242")
    let runner = FakeRunner([command: .init(hangs: true)])
    let awake = KeepAwake(console: Console(runner: runner))
    let run = Task { await awake.run(untilPID: 4242) }
    await eventually { runner.executed == [command] }
    #expect(awake.state == .whileRunning(pid: 4242))
    awake.stop()
    await run.value
    #expect(awake.state == .off)
}

@MainActor @Test func goesBackToOffWhenCaffeinateExitsOnItsOwn() async {
    let runner = FakeRunner([Command("caffeinate", "-di", "-t", "60"): .init()])
    let awake = KeepAwake(console: Console(runner: runner))
    await awake.run(for: 60)
    #expect(awake.state == .off)
}

@MainActor @Test func startingAgainReplacesTheRunningOne() async {
    let runner = FakeRunner([Command("caffeinate", "-di", "-t", "60"): .init(hangs: true), Command("caffeinate", "-di", "-t", "120"): .init(hangs: true)])
    let console = Console(runner: runner)
    let awake = KeepAwake(console: console)
    let first = Task { await awake.run(for: 60) }
    await eventually { runner.executed.count == 1 }
    let second = Task { await awake.run(for: 120) }
    await first.value
    guard case .until(let end) = awake.state else { Issue.record("expected active"); return }
    #expect(abs(end.timeIntervalSinceNow - 120) < 5)
    awake.stop()
    await second.value
    #expect(console.sessions.map(\.state) == [.cancelled, .cancelled])
}

@MainActor @Test func cancellingActionsLeavesKeepAwakeRunning() async {
    let command = Command("caffeinate", "-di", "-t", "1800")
    let runner = FakeRunner([command: .init(hangs: true)])
    let console = Console(runner: runner)
    let awake = KeepAwake(console: console)
    let run = Task { await awake.run(for: 1800) }
    await eventually { runner.executed == [command] }
    #expect(!console.isRunning) // Keep Awake is background work, not a running action
    console.cancelAll()
    try? await Task.sleep(for: .milliseconds(50))
    guard case .until = awake.state else { Issue.record("Keep Awake was cancelled with the actions"); return }
    console.cancelAll(includingBackground: true) // what quitting does
    await run.value
    #expect(awake.state == .off)
}

@MainActor @Test func keepsAwakeUntilStoppedWithNoTimeLimit() async {
    let command = Command("caffeinate", "-di")
    let runner = FakeRunner([command: .init(hangs: true)])
    let awake = KeepAwake(console: Console(runner: runner))
    let run = Task { await awake.runUntilStopped() }
    await eventually { runner.executed == [command] }
    #expect(awake.state == .untilStopped)
    #expect(awake.command == command)
    awake.stop()
    await run.value
    #expect(awake.state == .off)
}
