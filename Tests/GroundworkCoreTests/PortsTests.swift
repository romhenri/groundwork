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
    let runner = FakeRunner([Ports.foldersCommand(pids: [12, 13, 14, 15, 16, 17, 18, 19]): .init(stdout: folders, exitCode: 1),
                             Ports.executablesCommand(pids: [12, 13]): .init(stdout: "   12 node\n   13 next-server (v16.5.1)\n")])
    let local = try await Ports.localServices(among: listeners, services: [BrewService(name: "postgresql@17", status: .started, pid: 97)],
                                              home: "/Users/dev", isRepository: { _ in false }, console: Console(runner: runner))
    #expect(local == [12: "shop/front", 13: "shop/back"])
}

@MainActor @Test func noListenersMeansNoLocalServicesAndNoCommand() async throws {
    let runner = FakeRunner()
    #expect(try await Ports.localServices(among: [], services: [], home: "/Users/dev", isRepository: { _ in false }, console: Console(runner: runner)).isEmpty)
    #expect(runner.executed.isEmpty)
}

@Test func moreThanThreeLocalServicesWarnAndMoreThanSixAreCritical() {
    #expect([0, 3, 4, 6, 7].map { LocalServicesLoad(count: $0) } == [.normal, .normal, .warning, .warning, .critical])
}

@MainActor @Test func editorsRunningInAProjectFolderAreNotLocalServices() async throws {
    let listeners = [21, 22, 23].map { Listener(port: 6000 + $0, process: "p", pid: Int32($0), user: "dev", addresses: ["*"]) }
    let folders = "p21\nfcwd\nn/Users/dev/GameDev/robot\np22\nfcwd\nn/Users/dev/Dev/api\np23\nfcwd\nn/Users/dev/Dev/desk\n"
    // An editor, a Python back end (Homebrew's interpreter is a Python.app) and an Electron app run from its own project.
    let executables = """
       21 /private/var/folders/x/AppTranslocation/1/d/Godot.app/Contents/MacOS/Godot
       22 /opt/homebrew/Cellar/python@3.14/3.14.0/Frameworks/Python.framework/Versions/3.14/Resources/Python.app/Contents/MacOS/Python
       23 /Users/dev/Dev/desk/node_modules/electron/dist/Electron.app/Contents/MacOS/Electron
    """
    let runner = FakeRunner([Ports.foldersCommand(pids: [21, 22, 23]): .init(stdout: folders),
                             Ports.executablesCommand(pids: [21, 22, 23]): .init(stdout: executables)])
    #expect(try await Ports.localServices(among: listeners, services: [], home: "/Users/dev", isRepository: { _ in false }, console: Console(runner: runner)) == [22: "Dev/api", 23: "desk"])
}

@MainActor @Test func localServicesAreNamedAfterTheirRepository() async throws {
    // A repository's root, two parts of one repository, separate front and back repositories, and a folder with no repository.
    let cases: [(folder: String, name: String)] = [
        ("Dev/en-math", "en-math"), ("Dev/shop/apps/front", "shop/front"), ("Dev/shop/services/orders", "shop/orders"),
        ("Dev/blog/frontend", "blog/frontend"), ("Dev/blog/Backend", "blog/Backend"), ("Test/demo", "demo"), ("api", "api"),
    ]
    let repositories: Set = ["/Users/dev/Dev/en-math", "/Users/dev/Dev/shop", "/Users/dev/Dev/blog/frontend", "/Users/dev/Dev/blog/Backend"]
    let pids = cases.indices.map { Int32($0 + 1) }
    let listeners = pids.map { Listener(port: 3000 + Int($0), process: "node", pid: $0, user: "dev", addresses: ["*"]) }
    let folders = zip(pids, cases).map { "p\($0)\nfcwd\nn/Users/dev/\($1.folder)\n" }.joined()
    let runner = FakeRunner([Ports.foldersCommand(pids: pids): .init(stdout: folders),
                             Ports.executablesCommand(pids: pids): .init(stdout: pids.map { "\($0) node\n" }.joined())])
    let names = try await Ports.localServices(among: listeners, services: [], home: "/Users/dev",
                                              isRepository: { repositories.contains($0) }, console: Console(runner: runner))
    #expect(names == Dictionary(uniqueKeysWithValues: zip(pids, cases.map(\.name))))
    #expect(mergeServices(listeners: listeners, services: [], projects: names).map(\.project) == cases.map(\.name))
}

@Test func servicesOpenAtAnAddressTheyListenOn() {
    func location(_ addresses: String...) -> String {
        let l = Listener(port: 3847, process: "node", pid: 12, user: "dev", addresses: addresses)
        #expect(l.url.absoluteString == "http://\(l.location)")
        return l.location
    }
    #expect(location("127.0.0.1") == "127.0.0.1:3847")
    #expect(location("192.168.0.10") == "192.168.0.10:3847")
    #expect(location("*") == "localhost:3847")
    #expect(location("[::1]") == "localhost:3847")
    #expect(location("127.0.0.1", "[::1]") == "localhost:3847")
}
