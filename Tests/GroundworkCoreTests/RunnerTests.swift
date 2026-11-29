import Foundation
import Testing
import GroundworkCore

// Real-process tests for the runner, against harmless system binaries.

@Test func streamsStdoutAndExitCode() async throws {
    let out = try await ProcessRunner().collect(Command("echo", "hello", "world"))
    #expect(out.stdout == "hello world\n")
    #expect(out.exitCode == 0)
}

@Test func reportsNonZeroExit() async throws {
    let out = try await ProcessRunner().collect(Command("false"))
    #expect(out.exitCode == 1)
}

@Test func separatesStderrAndKeepsTrailingLineWithoutNewline() async throws {
    let out = try await ProcessRunner().collect(Command("sh", "-c", "echo out; printf err >&2"))
    #expect(out.stdout == "out\n")
    #expect(out.stderr == "err\n")
}

@Test func cancellingTerminatesTheProcess() async throws {
    let started = Date()
    let task = Task { try await ProcessRunner().collect(Command("sleep", "30")) }
    try await Task.sleep(for: .milliseconds(200))
    task.cancel()
    let out = try await task.value
    #expect(out.exitCode == nil)
    #expect(Date().timeIntervalSince(started) < 5)
}

@Test func missingBinaryThrowsNotFound() async {
    await #expect(throws: CLIError.notFound("definitely-not-a-cli")) {
        try await ProcessRunner().collect(Command("definitely-not-a-cli"))
    }
    #expect(ProcessRunner().locate("definitely-not-a-cli") == nil)
    #expect(ProcessRunner().locate("echo") == "/bin/echo")
}

@Test func displayIsShellQuoted() {
    #expect(Command("brew", "info", "--json=v2", "--installed").display == "brew info --json=v2 --installed")
    #expect(Command("sh", "-c", "echo it's").display == "sh -c 'echo it'\\''s'")
}
