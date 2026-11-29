import Testing
import GroundworkCore

@MainActor @Test func detectsInstalledToolWithVersionAndStreamsToConsole() async {
    let runner = FakeRunner([
        Command("brew", "--version"): .init(stdout: "Homebrew 7.0.17\n"),
        Command("mo", "--version"): .init(stdout: "\nMole version 1.73.0\n"),
    ])
    let console = Console(runner: runner)
    let tools = await detectTools(console: console)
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
    #expect(tools[1] == ToolStatus(name: "mo", version: nil))
    #expect(runner.executed == [Command("brew", "--version")])
}

@MainActor @Test func quietRunReturnsOutputButOnlySummarizesItInTheConsole() async throws {
    let list = Command("brew", "info", "--json=v2", "--installed")
    let console = Console(runner: FakeRunner([list: .init(stdout: "{\n}\n", stderr: "Warning: x\n")]))
    let out = try await console.run(list, quiet: true)
    #expect(out.stdout == "{\n}\n")
    #expect(console.sessions[0].lines.map(\.text) == ["Warning: x", "(2 lines of output parsed by Groundwork)"])
}
