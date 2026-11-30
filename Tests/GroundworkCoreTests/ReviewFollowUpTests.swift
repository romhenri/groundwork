import Foundation
import Testing
import GroundworkCore

private func tempHistory() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("gw-\(UUID()).json") }

@MainActor @Test func previewsAreRecordedInHistoryToo() async {
    let runner = FakeRunner([Command("brew", "cleanup", "--dry-run"): .init(stdout: "Would remove: /x (1MB)\n"), Command("brew", "cleanup"): .init()])
    let history = History(file: tempHistory())
    let flow = ActionFlow(Brew.cleanup, console: Console(runner: runner), history: history)
    await flow.start()
    flow.decline()
    #expect(history.records.map(\.command) == ["brew cleanup --dry-run"])
    #expect(history.records.first?.summary == "This removes 1 item from Homebrew. Run?")
}

@MainActor @Test func historyKeepsOnlyTheNewestRuns() {
    let file = tempHistory()
    let history = History(file: file)
    for i in 0..<(History.limit + 3) {
        history.append(RunRecord(title: "t", command: "c\(i)", started: Date(), duration: 0, exitCode: 0, summary: "", output: ""))
    }
    #expect(History(file: file).records.count == History.limit)
    #expect(History(file: file).records.first?.command == "c3")
}

@Test func runningServicesCountsListenersAndPortlessRunningServices() {
    let pg = BrewService(name: "postgresql@17", status: .started, pid: 97)
    let worker = BrewService(name: "worker", status: .started, pid: 55)
    let redis = BrewService(name: "redis", status: .notLoaded, pid: nil)
    let listeners = [
        Listener(port: 5432, process: "postgres", pid: 97, user: "dev", addresses: ["*"]),
        Listener(port: 3000, process: "node", pid: 12, user: "dev", addresses: ["*"]),
    ]
    // postgres (port + service) and node (port) and worker (running, no port); redis is not running.
    #expect(runningServiceCount(listeners: listeners, services: [pg, worker, redis]) == 3)
}

@Test func quickMaintenanceRunsMoleOnlyWhenInstalled() {
    #expect(quickMaintenanceActions(moleInstalled: true).map(\.command) == [Command("brew", "cleanup"), Command("mo", "clean")])
    #expect(quickMaintenanceActions(moleInstalled: false).map(\.command) == [Command("brew", "cleanup")])
}

@Test func numbersFollowTheUILanguage() {
    let pt = Locale(identifier: "pt-BR")
    #expect(formatDuration(0.4, locale: pt) == "0,4 s")
    #expect(formatDuration(14.2, locale: pt) == "14 s")
    #expect(spaced("5.05GB", locale: pt) == "5,05 GB")
    #expect(spaced("1234.5MB", locale: Locale(identifier: "en")) == "1234.5 MB")
}

@Test func directorySizeAddsUpFilesInSubfolders() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("gw-size-\(UUID())")
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: true)
    try Data(count: 10_000).write(to: dir.appendingPathComponent("a"))
    try Data(count: 20_000).write(to: dir.appendingPathComponent("sub/b"))
    #expect(directorySize(dir) >= 30_000)
    #expect(directorySize(dir.appendingPathComponent("missing")) == 0)
}
