import Foundation

/// Test double for `CLIRunner`: replays recorded output per command and records what was executed.
/// A command with no recording is treated as not installed.
public final class FakeRunner: CLIRunner, @unchecked Sendable {
    public struct Response: Sendable {
        public var stdout: String
        public var stderr: String
        public var exitCode: Int32
        /// Never exits on its own (like `caffeinate` or `--watch`); ends only when cancelled.
        public var hangs: Bool
        public init(stdout: String = "", stderr: String = "", exitCode: Int32 = 0, hangs: Bool = false) {
            self.stdout = stdout
            self.stderr = stderr
            self.exitCode = exitCode
            self.hangs = hangs
        }
    }

    private let lock = NSLock()
    private var responses: [Command: Response]
    private var _executed: [Command] = []

    public init(_ responses: [Command: Response] = [:]) { self.responses = responses }

    public var executed: [Command] { lock.withLock { _executed } }

    public func set(_ command: Command, _ response: Response) { lock.withLock { responses[command] = response } }

    public func locate(_ executable: String) -> String? {
        lock.withLock { responses.keys.contains { $0.executable == executable } } ? "/fake/bin/\(executable)" : nil
    }

    public func run(_ command: Command) -> AsyncThrowingStream<RunEvent, Error> {
        let response: Response? = lock.withLock {
            guard let r = responses[command] else { return nil }
            _executed.append(command)
            return r
        }
        return AsyncThrowingStream { c in
            guard let response else { return c.finish(throwing: CLIError.notFound(command.executable)) }
            Self.lines(response.stdout).forEach { c.yield(.stdout($0)) }
            Self.lines(response.stderr).forEach { c.yield(.stderr($0)) }
            if response.hangs { return } // finished by onTermination when the consumer is cancelled
            c.yield(.exit(response.exitCode))
            c.finish()
        }
    }

    private static func lines(_ s: String) -> [String] {
        var parts = s.components(separatedBy: "\n")
        if parts.last == "" { parts.removeLast() }
        return parts
    }
}
