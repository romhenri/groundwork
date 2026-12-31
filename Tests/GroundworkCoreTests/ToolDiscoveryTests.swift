import Foundation
import Testing
import GroundworkCore

private func listed(_ help: String, _ tool: String) -> [String] {
    parseHelp(help, tool: tool).map { "\($0.arguments.joined(separator: " ")): \($0.detail)" }
}

@Test func readsGitHubCLIHelp() {
    let help = """
    Work seamlessly with GitHub from the command line.

    USAGE
      gh <command> <subcommand> [flags]

    CORE COMMANDS
      auth:          Authenticate gh and git with GitHub
      pr:            Manage pull requests

    ADDITIONAL COMMANDS
      api:           Make an authenticated GitHub API request

    HELP TOPICS
      accessibility: Learn about GitHub CLI's accessibility experiences

    FLAGS
      --help      Show help for command

    EXAMPLES
      $ gh issue create

    LEARN MORE
      Use `gh <command> <subcommand> --help` for more information about a command.
    """
    #expect(listed(help, "gh") == ["auth: Authenticate gh and git with GitHub", "pr: Manage pull requests", "api: Make an authenticated GitHub API request"])
    #expect(helpSummary(help, tool: "gh") == "Work seamlessly with GitHub from the command line.")
}

@Test func readsDockerHelp() {
    let help = """
    Usage:  docker [OPTIONS] COMMAND

    A self-sufficient runtime for containers

    Common Commands:
      run         Create and run a new container from an image
      ps          List containers

    Management Commands:
      buildx*     Docker Buildx
      system      Manage Docker

    Global Options:
          --config string      Location of client config files
      -D, --debug              Enable debug mode

    Run 'docker COMMAND --help' for more information on a command.
    """
    #expect(listed(help, "docker") == ["run: Create and run a new container from an image", "ps: List containers", "buildx: Docker Buildx", "system: Manage Docker"])
    #expect(helpSummary(help, tool: "docker") == "A self-sufficient runtime for containers")
}

@Test func readsGitHelpWithGroupsInsideTheList() {
    let help = """
    usage: git [-v | --version] [-h | --help] [-C <path>] [-c <name>=<value>]
               <command> [<args>]

    These are common Git commands used in various situations:

    start a working area (see also: git help tutorial)
       clone     Clone a repository into a new directory

    examine the history and state (see also: git help revisions)
       log       Show commit logs

    'git help -a' and 'git help -g' list available subcommands and some
    concept guides.
    """
    #expect(listed(help, "git") == ["clone: Clone a repository into a new directory", "log: Show commit logs"])
}

@Test func readsCargoAliasesAndClapLongHelp() {
    #expect(listed("""
    Commands:
        build, b    Compile the current package
        ...         See all commands with --list
    """, "cargo") == ["build: Compile the current package"])
    #expect(listed("""
    Commands:
      init
              Create a new project

              More about init here
      add <FILE>
              Add a file
      help
              Print this message

    Options:
      -h, --help
              Print help
    """, "x") == ["init: Create a new project", "add: Add a file"])
}

@Test func readsArgparseAndCommanderHelp() {
    #expect(listed("""
    usage: pipx [-h] {install,run} ...

    Install and execute apps from Python packages.

    subcommands:
      Get help for commands with pipx COMMAND --help

      {install,run}
        install             Install a package
        a-very-long-command-name
                            Wrapped description

    options:
      -h, --help            show this help message and exit
    """, "pipx") == ["install: Install a package", "a-very-long-command-name: Wrapped description"])
    #expect(listed("""
    Usage: tool [options] [command]

    Options:
      -V, --version           output the version number

    Commands:
      serve|s [options] <dir>  Serve a folder
      db:migrate               Migrate
      help [command]           display help for command
    """, "tool") == ["serve: Serve a folder", "db:migrate: Migrate"])
}

@Test func readsNpmNamesOverSeveralLines() {
    let help = """
    npm <command>

    Usage:

    npm install        install all the dependencies in your project
    npm run <foo>      run the script named <foo>

    All commands:

        access, adduser, audit, bugs,
        cache, ci,
        whoami

    Specify configs in the ini-formatted file:
        /Users/me/.npmrc
    """
    #expect(parseHelp(help, tool: "npm").map(\.arguments) == [["access"], ["adduser"], ["audit"], ["bugs"], ["cache"], ["ci"], ["whoami"]])
}

@Test func readsToolsThatOnlyShowExamplesOrPrefixTheirName() {
    #expect(listed("""
    Example usage:
      brew search TEXT|/REGEX/
      brew info [FORMULA|CASK...]
      brew update

    Troubleshooting:
      brew config

    Further help:
      brew commands
      man brew
    """, "brew") == ["search: ", "info: ", "update: ", "config: ", "commands: "])
    #expect(listed("""
    COMMANDS
      mo                   Main menu
      mo clean             Free up disk space
    """, "mo") == ["clean: Free up disk space"])
}

@Test func helpWithoutCommandsGivesNone() {
    let help = """
    usage: rg [OPTIONS] PATTERN [PATH ...]

    options:
      -i, --ignore-case    Search case insensitively.
          --files          Print each file that would be searched.
    """
    #expect(parseHelp(help, tool: "rg").isEmpty)
    #expect(parseHelp("", tool: "x").isEmpty)
}

@Test func ignoresTerminalColors() {
    #expect(listed("\u{1B}[1mCommands:\u{1B}[0m\n  \u{1B}[36mbuild\u{1B}[0m   Build it", "x") == ["build: Build it"])
}

@MainActor @Test func discoversFromHelpAndVersionOnly() async throws {
    let runner = FakeRunner([
        Command("x", "--version"): .init(stdout: "x 1.2\n"),
        Command("x", "--help"): .init(stderr: "Does x.\n\nCommands:\n  go   Goes\n", exitCode: 2), // help on stderr, non-zero exit
    ])
    let found = try await discoverTool("x", console: Console(runner: runner))
    #expect(found.version == "x 1.2")
    #expect(found.summary == "Does x.")
    #expect(found.commands.map(\.arguments) == [["go"]])
    #expect(runner.executed == [Command("x", "--version"), Command("x", "--help")])
}

@MainActor @Test func discoveringAMissingToolRunsNothing() async {
    let runner = FakeRunner()
    await #expect(throws: CLIError.notFound("nope")) { try await discoverTool("nope", console: Console(runner: runner)) }
    #expect(runner.executed.isEmpty)
}

@MainActor @Test func aToolThatNeverAnswersTimesOut() async throws {
    let runner = FakeRunner([Command("x", "--version"): .init(hangs: true), Command("x", "--help"): .init(hangs: true)])
    let found = try await discoverTool("x", console: Console(runner: runner), timeout: .milliseconds(20))
    #expect(found == ToolDiscovery(version: nil, summary: "", commands: []))
}
