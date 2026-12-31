import Foundation
import Testing
import GroundworkCore

@MainActor @Test func detectsInstalledToolWithVersionAndStreamsToConsole() async {
    let runner = FakeRunner([
        Command("brew", "--version"): .init(stdout: "Homebrew 7.0.17\n"),
        Command("mo", "--version"): .init(stdout: "\nMole version 1.73.0\n"),
    ])
    let console = Console(runner: runner)
    let tools = await detectTools(console: console, tools: ["brew", "mo"])
    #expect(tools == [
        ToolStatus(name: "brew", version: "Homebrew 7.0.17"),
        ToolStatus(name: "mo", version: "Mole version 1.73.0"),
    ])
    #expect(console.sessions.map(\.command.display) == ["brew --version", "mo --version"])
    #expect(console.sessions[1].text.contains("Mole version 1.73.0"))
}

@MainActor @Test func missingToolIsReportedWithoutRunningIt() async {
    let runner = FakeRunner([Command("brew", "--version"): .init(stdout: "Homebrew 7.0.17\n")])
    let tools = await detectTools(console: Console(runner: runner))
    #expect(tools.contains(ToolStatus(name: "mo", version: nil)))
    #expect(runner.executed == [Command("brew", "--version")])
}

@MainActor @Test func quietRunReturnsOutputButOnlySummarizesItInTheConsole() async throws {
    let list = Command("brew", "info", "--json=v2", "--installed")
    let console = Console(runner: FakeRunner([list: .init(stdout: "{\n}\n", stderr: "Warning: x\n")]))
    let out = try await console.run(list, quiet: true)
    #expect(out.stdout == "{\n}\n")
    #expect(console.sessions[0].lines.map(\.text) == ["Warning: x", "(2 lines of output parsed by Groundwork)"])
}

@MainActor @Test func missingMoleInstallsThroughBrewAndIsDetectedAfterwards() async {
    let runner = FakeRunner([
        Command("brew", "--version"): .init(stdout: "Homebrew 7.0.17\n"),
        Command("brew", "install", "mole"): .init(stdout: "==> Pouring mole\n"),
    ])
    let console = Console(runner: runner)
    #expect(await detectTools(console: console).contains(ToolStatus(name: "mo", version: nil)))

    let install = try! #require(installAction(for: "mo"))
    #expect(install.command == Command("brew", "install", "mole"))
    #expect(install.title == "Install Mole")
    let flow = ActionFlow(install, console: console,
                          history: History(file: FileManager.default.temporaryDirectory.appendingPathComponent("gw-\(UUID()).json")))
    await flow.start()
    #expect(flow.phase == .finished("mole installed in 0.0 s."))

    runner.set(Command("mo", "--version"), .init(stdout: "Mole version 1.73.0\n")) // now on disk
    #expect(await detectTools(console: console).contains(ToolStatus(name: "mo", version: "Mole version 1.73.0")))
}

@Test func homebrewItselfIsNeverInstalledByGroundwork() {
    #expect(installAction(for: "brew") == nil)
    #expect(homebrewInstallCommand.hasPrefix("/bin/bash -c \"$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\""))
}

@MainActor @Test func pipIsDetectedAsAnOptionalToolWithAShortVersion() async {
    let runner = FakeRunner([Command("pip3", "--version"): .init(stdout: "pip 25.2 from /opt/homebrew/lib/python3.13/site-packages/pip (python 3.13)\n")])
    let tools = await detectTools(console: Console(runner: runner), tools: ["pip3"])
    #expect(tools == [ToolStatus(name: "pip3", version: "pip 25.2")])
    #expect(knownTools.contains("pip3"))
    #expect(isOptionalTool("pip3"))
    #expect(installAction(for: "pip3")?.command == Command("brew", "install", "python"))
}

@MainActor @Test func dockerIsDetectedAsOptionalAndInstallsDockerDesktop() async {
    let runner = FakeRunner([Command("docker", "--version"): .init(stdout: "Docker version 28.3.2, build 578ccf6\n")])
    let tools = await detectTools(console: Console(runner: runner), tools: ["docker"])
    #expect(tools == [ToolStatus(name: "docker", version: "Docker version 28.3.2, build 578ccf6")])
    #expect(isOptionalTool("docker"))
    #expect(installAction(for: "docker")?.command == Command("brew", "install", "--cask", "docker-desktop"))
}
