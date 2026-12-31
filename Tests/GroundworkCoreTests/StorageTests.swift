import Foundation
import Testing
import GroundworkCore

private func tempHistory() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("gw-\(UUID()).json") }

@MainActor @Test func runningAfterAnEstimateConfirmsWithoutASecondDryRun() async {
    let runner = FakeRunner([Command("mo", "clean"): .init(stdout: "Removed: 1.00GB · 3 items\n")])
    let estimate = Estimate(bytes: 1_000_000_000, items: ["a", "b", "c"], message: "This removes 3 items (1.00 GB). Run?")
    let flow = ActionFlow(Mole.clean.confirming(estimate), console: Console(runner: runner), history: History(file: tempHistory()))
    await flow.start()
    #expect(flow.phase == .confirm(Preview(items: ["a", "b", "c"], message: "This removes 3 items (1.00 GB). Run?")))
    #expect(runner.executed.isEmpty)
    await flow.confirm()
    #expect(runner.executed == [Command("mo", "clean")])
}

@MainActor @Test func moleTasksEstimateFromTheirDryRuns() async throws {
    let runner = FakeRunner([
        Command("mo", "clean", "--dry-run"): .init(stdout: try fixture("mo-clean-dry-run.txt")),
        Command("mo", "purge", "--dry-run"): .init(stdout: try fixture("mo-purge-dry-run.txt")),
        Command("mo", "installer", "--dry-run"): .init(stdout: "Would remove 2 installers, free 812.40MB\n"),
    ])
    let console = Console(runner: runner)
    let clean = try await MoleTask.clean.estimate(console)
    #expect(clean.bytes == 5_050_000_000)
    #expect(clean.items.first == "User app cache · 17 items, 857.0MB")
    #expect(try await MoleTask.purge.estimate(console).bytes == 1_490_000_000)
    let installers = try await MoleTask.installer.estimate(console)
    #expect(installers.bytes == 812_400_000)
    #expect(MoleTask.installer.action == nil) // interactive picker: run in Terminal
    #expect(MoleTask.installer.terminalCommand == Command("mo", "installer"))
}

@MainActor @Test func cacheTargetEstimatesTheFolderTheToolReports() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("gw-npm-\(UUID())")
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("_cacache"), withIntermediateDirectories: true)
    try Data(count: 50_000).write(to: dir.appendingPathComponent("_cacache/blob"))
    let console = Console(runner: FakeRunner([Command("npm", "config", "get", "cache"): .init(stdout: dir.path + "\n")]))
    let npm = try #require(CleanupTarget.all.first { $0.id == "npm" })
    #expect(npm.command == Command("npm", "cache", "clean", "--force"))
    let estimate = try await npm.estimate(console)
    #expect(estimate.bytes >= 50_000)
    #expect(estimate.items == [dir.appendingPathComponent("_cacache").path])
}

@MainActor @Test func homebrewTargetUsesItsDryRun() async throws {
    let console = Console(runner: FakeRunner([
        Command("brew", "cleanup", "--prune=all", "--dry-run"): .init(stdout: try fixture("brew-cleanup-dry-run.txt")),
    ]))
    let brew = try #require(CleanupTarget.all.first { $0.id == "brew" })
    let estimate = try await brew.estimate(console)
    #expect(estimate.bytes == 221_400_000)
    #expect(estimate.items.count == 6)
}

@Test func dockerReclaimableSpaceIsSummed() {
    let df = """
    {"Active":"2","Reclaimable":"1.1GB (34%)","Size":"3.2GB","TotalCount":"5","Type":"Images"}
    {"Active":"0","Reclaimable":"512.5kB (100%)","Size":"512.5kB","TotalCount":"3","Type":"Containers"}
    {"Active":"1","Reclaimable":"0B (0%)","Size":"80MB","TotalCount":"1","Type":"Local Volumes"}
    """
    let e = CleanupTarget.parseDockerDF(df)
    #expect(e.bytes == 1_100_512_500)
    #expect(e.items == ["Images: 1.1GB", "Containers: 512.5kB"])
}

@Test func onlyTargetsWhoseToolIsInstalledAreOffered() {
    let runner = FakeRunner([Command("npm", "--version"): .init(), Command("uv", "--version"): .init()])
    #expect(CleanupTarget.available(runner: runner).map(\.id) == ["npm", "uv"])
}

@Test func byteSizesFollowTheUILanguage() {
    #expect(formatBytes(274_900_000, locale: Locale(identifier: "en")) == "274.9 MB")
    #expect(formatBytes(274_900_000, locale: Locale(identifier: "pt-BR")) == "274,9 MB")
}

@MainActor @Test func slimEstimatesIntelCodeAndRunsInTerminal() async throws {
    let dryRun = """
    ○ DRY RUN MODE, No apps will be changed

      Google Chrome            586.4MB
      iTerm                     90.3MB
      Telegram                   552KB

    3 apps, 677.3MB of Intel code
    """
    let console = Console(runner: FakeRunner([Command("mo", "slim", "--dry-run"): .init(stdout: dryRun)]))
    let e = try await MoleTask.slim.estimate(console)
    #expect(e.bytes == 677_300_000)
    #expect(e.items == ["Google Chrome · 586.4MB", "iTerm · 90.3MB", "Telegram · 552KB"])
    #expect(MoleTask.slim.action == nil)
    #expect(MoleTask.slim.terminalCommand == Command("mo", "slim"))
}

@Test func uninstallHasNoEstimateOnlyTerminal() {
    #expect(MoleTask.uninstall.dryRun == nil)
    #expect(MoleTask.uninstall.terminalCommand == Command("mo", "uninstall"))
    #expect(MoleTask.all.map(\.id) == ["clean", "purge", "installer", "slim", "uninstall"])
}

private func cleanup(_ id: String, bytes: Int64, items: [String]) -> (action: Action, estimate: Estimate) {
    let estimate = Estimate(bytes: bytes, items: items, message: "")
    return (CleanupTarget.all.first { $0.id == id }!.action(estimate), estimate)
}

@MainActor @Test func clearAllConfirmsOnceThenRunsEveryCleanup() async throws {
    let npm = Command("npm", "cache", "clean", "--force"), uv = Command("uv", "cache", "clean")
    let runner = FakeRunner([npm: .init(), uv: .init()])
    let history = History(file: tempHistory())
    let batch = try #require(Action.batch(title: "Clear all", [
        cleanup("npm", bytes: 1_000_000_000, items: ["/npm"]),
        cleanup("pip", bytes: 0, items: []), // nothing to clean: left out
        cleanup("uv", bytes: 2_000_000_000, items: ["/uv"]),
    ]))
    #expect(batch.commands == [npm, uv])
    let flow = ActionFlow(batch, console: Console(runner: runner), history: history)
    await flow.start()
    guard case .confirm(let preview) = flow.phase else { Issue.record("expected a confirmation"); return }
    #expect(preview.items.count == 2)
    #expect(preview.message.contains(formatBytes(3_000_000_000)))
    #expect(runner.executed.isEmpty)
    await flow.confirm()
    #expect(runner.executed == [npm, uv])
    #expect(history.records.map(\.command) == [npm.display, uv.display])
    guard case .finished = flow.phase else { Issue.record("expected finished"); return }
}

@MainActor @Test func clearAllKeepsGoingAfterAFailureAndReportsIt() async throws {
    let docker = Command("docker", "system", "prune", "-f"), uv = Command("uv", "cache", "clean")
    let runner = FakeRunner([docker: .init(exitCode: 1), uv: .init()])
    let batch = try #require(Action.batch(title: "Clear all", [
        cleanup("docker", bytes: 1, items: ["Images: 1B"]), cleanup("uv", bytes: 1, items: ["/uv"]),
    ]))
    let flow = ActionFlow(batch, console: Console(runner: runner), history: History(file: tempHistory()))
    await flow.start()
    await flow.confirm()
    #expect(runner.executed == [docker, uv])
    guard case .failed(let message) = flow.phase else { Issue.record("expected failed"); return }
    #expect(message.contains(docker.display))
}

@MainActor @Test func stoppingClearAllSkipsTheRest() async throws {
    let npm = Command("npm", "cache", "clean", "--force"), uv = Command("uv", "cache", "clean")
    let runner = FakeRunner([npm: .init(hangs: true), uv: .init()])
    let batch = try #require(Action.batch(title: "Clear all", [
        cleanup("npm", bytes: 1, items: ["/npm"]), cleanup("uv", bytes: 1, items: ["/uv"]),
    ]))
    let flow = ActionFlow(batch, console: Console(runner: runner), history: History(file: tempHistory()))
    await flow.start()
    let run = Task { await flow.confirm() }
    while runner.executed.isEmpty { await Task.yield() }
    run.cancel()
    await run.value
    #expect(flow.phase == .cancelled)
    #expect(runner.executed == [npm])
}

@Test func clearAllWithNothingToCleanIsNil() {
    #expect(Action.batch(title: "Clear all", [cleanup("npm", bytes: 0, items: [])]) == nil)
}
