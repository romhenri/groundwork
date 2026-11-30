import Foundation
import Testing
import GroundworkCore

@Test func parsesSystemHealth() throws {
    let h = try Mole.parseStatus(Data(try fixture("mo-status.json").utf8))
    #expect(h.score == 80)
    #expect(h.message == "Good: Memory Pressure, Disk Almost Full")
    #expect(Int(h.cpuUsage) == 17)
    #expect(Int(h.memoryUsedPercent) == 76)
    #expect(h.memoryPressure == "warn")
    #expect(h.memoryUsed == 13_216_169_984)
    #expect(h.memoryTotal == 17_179_869_184)
    #expect(Int(h.diskUsedPercent ?? 0) == 92)
    #expect(h.model == "MacBook Air · Apple M4")
}

@Test func parsesMachineWideOverviewLargestFirst() throws {
    let map = try Mole.parseAnalyze(Data(try fixture("mo-analyze-overview.json").utf8))
    #expect(map.entries.count == 9)
    #expect(map.entries.first?.name == "Home")
    #expect(map.entries.map(\.size) == map.entries.map(\.size).sorted(by: >))
    #expect(map.partial)
    #expect(map.totalSize == 104_108_420_273)
}

@Test func parsesDirectoryScanWithLargeFiles() throws {
    let map = try Mole.parseAnalyze(Data(try fixture("mo-analyze-dir.json").utf8))
    #expect(map.entries.map(\.name) == ["web-app", "api", "notes.md"])
    #expect(map.entries.last?.isDirectory == false)
    #expect(map.largeFiles.map(\.name) == ["dump.sql.zip"])
    #expect(!map.partial)
    #expect(Mole.analyze(path: "/Users/dev/Dev") == Command("mo", "analyze", "--json", "/Users/dev/Dev"))
    #expect(Mole.analyze(path: nil) == Command("mo", "analyze", "--json"))
}

@MainActor @Test func watchStreamsSnapshotsThroughAConsoleSession() async throws {
    let line = try fixture("mo-status.json").replacingOccurrences(of: "\n", with: "")
    let second = line.replacingOccurrences(of: "\"health_score\": 80", with: "\"health_score\": 75")
    let console = Console(runner: FakeRunner([Mole.watchCommand: .init(stdout: line + "\n" + second + "\n")]))
    var scores: [Int] = []
    for try await health in Mole.watch(console: console) { scores.append(health.score) }
    #expect(scores == [80, 75])
    #expect(console.sessions.map(\.command) == [Mole.watchCommand])
    #expect(console.sessions[0].state == .exited(0))
}

@MainActor @Test func loadsOneHealthSnapshot() async throws {
    let console = Console(runner: FakeRunner([Mole.statusCommand: .init(stdout: try fixture("mo-status.json"))]))
    let health = try await Mole.loadStatus(console: console)
    #expect(health.score == 80)
    #expect(console.sessions.map(\.command) == [Mole.statusCommand])
}
