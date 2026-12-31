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

@MainActor @Test func localServicesAreProcessesRunFromAProjectFolder() async throws {
    func listener(_ port: Int, _ pid: Int32) -> Listener {
        Listener(port: port, process: "p\(pid)", pid: pid, user: "dev", addresses: ["*"])
    }
    // 12 is a front end on two ports, 13 a back end, 14 a system daemon, 15 and 16 installed apps,
    // 17 another user's folder, 18 sits in the home folder itself, 97 a brew service, 19 is gone by the time lsof looks.
    let listeners = [listener(3000, 12), listener(3001, 12), listener(8080, 13), listener(5000, 14), listener(6000, 15),
                     listener(6001, 16), listener(6002, 17), listener(6003, 18), listener(5432, 97), listener(6004, 19)]
    let folders = """
    p12\nfcwd\nn/Users/dev/Dev/shop/front
    p13\nfcwd\nn/Users/dev/Dev/shop/back
    p14\nfcwd\nn/
    p15\nfcwd\nn/Users/dev/Library/Containers/com.docker.docker/Data
    p16\nfcwd\nn/Users/dev/.ollama
    p17\nfcwd\nn/Users/developer/site
    p18\nfcwd\nn/Users/dev
    """
    let runner = FakeRunner([Ports.foldersCommand(pids: [12, 13, 14, 15, 16, 17, 18, 19]): .init(stdout: folders, exitCode: 1)])
    let local = try await Ports.localServices(among: listeners, services: [BrewService(name: "postgresql@17", status: .started, pid: 97)],
                                              home: "/Users/dev", console: Console(runner: runner))
    #expect(local == [12, 13])
}

@MainActor @Test func noListenersMeansNoLocalServicesAndNoCommand() async throws {
    let runner = FakeRunner()
    #expect(try await Ports.localServices(among: [], services: [], home: "/Users/dev", console: Console(runner: runner)).isEmpty)
    #expect(runner.executed.isEmpty)
}

@Test func moreThanThreeLocalServicesWarnAndMoreThanSixAreCritical() {
    #expect([0, 3, 4, 6, 7].map { LocalServicesLoad(count: $0) } == [.normal, .normal, .warning, .warning, .critical])
}
