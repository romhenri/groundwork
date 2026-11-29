import Foundation
import Testing
import GroundworkCore

@Test func parsesListenersWithFullProcessNamesSortedByPort() throws {
    let listeners = Ports.parse(try fixture("lsof-listen.txt"))
    let control = listeners.filter { $0.process == "ControlCenter" }
    #expect(control.map(\.port) == [5000, 7000])
    #expect(control.first?.pid == 560)
    #expect(control.first?.user == "dev")
    #expect(listeners.map(\.port) == listeners.map(\.port).sorted())
}

@Test func sameProcessAndPortOnIPv4AndIPv6IsOneRow() {
    let text = "p97\ncpostgres\nLdev\nf7\nn127.0.0.1:5432\nf8\nn[::1]:5432\np12\ncnode\nLdev\nf3\nn*:3000\n"
    #expect(Ports.parse(text) == [
        Listener(port: 3000, process: "node", pid: 12, user: "dev", addresses: ["*"]),
        Listener(port: 5432, process: "postgres", pid: 97, user: "dev", addresses: ["127.0.0.1", "[::1]"]),
    ])
}

@MainActor @Test func noListenersIsAnEmptyListNotAnError() async throws {
    // lsof exits 1 when nothing matches.
    let console = Console(runner: FakeRunner([Ports.command: .init(exitCode: 1)]))
    #expect(try await Ports.load(console: console).isEmpty)
}

@MainActor @Test func stoppingAProcessNamesItAndWaitsForConfirmation() async {
    let node = Listener(port: 3000, process: "node", pid: 12, user: "dev", addresses: ["*"])
    let runner = FakeRunner([Command("kill", "12"): .init()])
    let flow = ActionFlow(Ports.stop(node), console: Console(runner: runner),
                          history: History(file: FileManager.default.temporaryDirectory.appendingPathComponent("gw-\(UUID()).json")))
    await flow.start()
    #expect(flow.phase == .confirm(Preview(items: ["node (PID 12) on port 3000"], message: "This stops node (PID 12). Run?")))
    #expect(runner.executed.isEmpty)
    await flow.confirm()
    #expect(runner.executed == [Command("kill", "12")])
    #expect(flow.phase == .finished("node (PID 12) stopped."))
}
