import Foundation
import Testing
import GroundworkCore

private func tempFile() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("gw-\(UUID()).json") }

@MainActor @Test func addedToolsSurviveRelaunchAndCanBeEditedAndRemoved() {
    let file = tempFile()
    let store = ToolStore(file: file)
    var gh = CustomTool(executable: "gh", summary: "GitHub", commands: [ToolCommand(arguments: ["pr", "list"], detail: "List")])
    store.save(gh)
    store.save(CustomTool(executable: "/opt/x/bin/tool"))
    #expect(ToolStore(file: file).tools == store.tools)
    #expect(store.tool("/opt/x/bin/tool")?.name == "tool")

    gh.name = "GitHub CLI"
    store.save(gh) // replaces in place, no second page
    #expect(ToolStore(file: file).tools.map(\.name) == ["GitHub CLI", "tool"])

    store.remove("gh")
    #expect(ToolStore(file: file).tools.map(\.id) == ["/opt/x/bin/tool"])
    #expect(store.saveError == nil)
}

@MainActor @Test func unreadableToolsFileIsSetAsideNotOverwritten() throws {
    let file = tempFile()
    try Data("oops".utf8).write(to: file)
    let store = ToolStore(file: file)
    store.save(CustomTool(executable: "gh"))
    let aside = file.deletingPathExtension().appendingPathExtension("unreadable.json")
    #expect(try String(contentsOf: aside, encoding: .utf8) == "oops")
    #expect(ToolStore(file: file).tools.count == 1)
}

@Test func iconIsTheInitialInASquare() {
    #expect(CustomTool(executable: "gh").symbol == "g.square")
    #expect(CustomTool(executable: "gh", name: "Ruff").symbol == "r.square")
    #expect(CustomTool(executable: "7z").symbol == "7.square")
    #expect(CustomTool(executable: "x", name: "Ágil").symbol == "terminal") // no such symbol
}

@Test func splitsArgumentsLikeAShellWithoutExpandingAnything() {
    #expect(splitArguments("  a  b ") == ["a", "b"])
    #expect(splitArguments(#"-m "two words" 'it''s' a\ b """#) == ["-m", "two words", "its", "a b", ""])
    #expect(splitArguments(#""a\"b\n""#) == [#"a"b\n"#])
    #expect(splitArguments("$HOME *.txt | rm; x") == ["$HOME", "*.txt", "|", "rm;", "x"])
    #expect(splitArguments("") == [])
    #expect(splitArguments("'open") == nil)
}

@MainActor @Test func plainCommandRunsWithTypedArgumentsAndKeepsItsOutput() async {
    let tool = CustomTool(executable: "gh")
    let action = tool.action(ToolCommand(arguments: ["pr", "view"]), extra: ["12"])
    #expect(action.command.display == "gh pr view 12")
    #expect(!action.isDestructive)
    let runner = FakeRunner([action.command: .init(stdout: "title\n")])
    let flow = ActionFlow(action, console: Console(runner: runner), history: History(file: tempFile()))
    await flow.start()
    guard case .finished(let summary) = flow.phase else { Issue.record("\(flow.phase)"); return }
    #expect(summary.hasPrefix("Finished in "))
    #expect(flow.output == "title\n")
}

@MainActor @Test func destructiveCommandNeverRunsWithoutConfirmation() async {
    let tool = CustomTool(executable: "docker")
    let command = ToolCommand(arguments: ["system"])
    #expect(!command.confirms)
    let action = tool.action(command, extra: ["prune"]) // destructive only through what was typed
    let runner = FakeRunner([action.command: .init()])
    let flow = ActionFlow(action, console: Console(runner: runner), history: History(file: tempFile()))
    await flow.start()
    guard case .confirm(let preview) = flow.phase else { Issue.record("\(flow.phase)"); return }
    #expect(preview.items == ["docker system prune"])
    #expect(runner.executed.isEmpty)
    flow.decline()
    #expect(runner.executed.isEmpty)
}

@MainActor @Test func dryRunOptionPreviewsBeforeConfirming() async {
    let tool = CustomTool(executable: "x")
    let action = tool.action(ToolCommand(arguments: ["sync"], dryRunOption: "--dry-run"), extra: ["a"])
    let dry = Command("x", "sync", "--dry-run", "a")
    let runner = FakeRunner([dry: .init(stdout: "would copy a\n\n"), action.command: .init()])
    let flow = ActionFlow(action, console: Console(runner: runner), history: History(file: tempFile()))
    await flow.start()
    guard case .confirm(let preview) = flow.phase else { Issue.record("\(flow.phase)"); return }
    #expect(preview.items == ["would copy a"])
    #expect(flow.output.isEmpty)
    await flow.confirm()
    #expect(runner.executed == [dry, Command("x", "sync", "a")])
}

@Test func guessesWhichCommandsRemoveThings() {
    for words in [["clean"], ["repo", "delete"], ["cache:clear"], ["push", "--force"], ["rm"], ["system-prune"], ["push", "-f"]] {
        #expect(looksDestructive(words), "\(words)")
    }
    for words in [["list"], ["pr", "view"], ["information"], ["cleaner"], []] { #expect(!looksDestructive(words), "\(words)") }
    #expect(ToolCommand(arguments: ["rm"], confirms: false).confirms == false) // the user's choice is kept…
    #expect(!CustomTool(executable: "x").action(ToolCommand(arguments: ["rm"], confirms: false)).isDestructive) // …and respected
}

@Test func rescanAddsNewCommandsAndKeepsEdits() {
    var tool = CustomTool(executable: "x", commands: [ToolCommand(arguments: ["a"], detail: "mine")])
    tool.merge([ToolCommand(arguments: ["a"], detail: "theirs"), ToolCommand(arguments: ["b"])])
    #expect(tool.commands.map(\.arguments) == [["a"], ["b"]])
    #expect(tool.commands[0].detail == "mine")
}

@Test func terminalCommandEscapesQuotesForAppleScript() {
    let action = openInTerminal(Command("x", #"say "hi" \ it's"#))
    #expect(action.command.arguments[1] == #"tell application "Terminal" to do script "x 'say \"hi\" \\ it'\\''s'""#)
}

@MainActor @Test func dockerIsRegisteredByDefaultUntilRemoved() {
    let file = tempFile()
    let store = ToolStore(file: file, defaults: [.docker])
    #expect(store.tools.map(\.name) == ["Docker"])
    store.save(CustomTool(executable: "gh"))
    #expect(ToolStore(file: file, defaults: [.docker]).tools.map(\.id) == ["docker", "gh"])
    store.remove("docker")
    #expect(ToolStore(file: file, defaults: [.docker]).tools.map(\.id) == ["gh"])
}

@Test func dockerConfirmsWhatStopsOrRemovesThings() {
    let docker = CustomTool.docker
    #expect(docker.symbol == "d.square")
    let confirmed = docker.commands.filter { docker.action($0).isDestructive }.map { $0.arguments.joined(separator: " ") }
    #expect(confirmed == ["stop", "restart", "container prune -f", "image prune -f"])
}
