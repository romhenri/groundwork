import Foundation

/// A CLI invocation. The string shown to the user and the arguments executed come from this one value,
/// so what Groundwork displays can never drift from what it runs.
public struct Command: Sendable, Hashable, Codable {
    public let executable: String
    public let arguments: [String]

    public init(_ executable: String, _ arguments: String...) { self.init(executable, arguments) }
    public init(_ executable: String, _ arguments: [String]) {
        self.executable = executable
        self.arguments = arguments
    }

    /// Shell-quoted, copy-pasteable form.
    public var display: String { ([executable] + arguments).map(Self.quote).joined(separator: " ") }

    private static func quote(_ s: String) -> String {
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_./=:,@%+"))
        if !s.isEmpty, s.unicodeScalars.allSatisfy(safe.contains) { return s }
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

public enum RunEvent: Sendable, Equatable {
    case stdout(String)
    case stderr(String)
    case exit(Int32)
}

public enum CLIError: Error, Equatable, CustomStringConvertible {
    case notFound(String)
    /// A data query exited non-zero; the message names the command, exit code and first stderr line.
    case failed(String)
    public var description: String {
        switch self {
        case .notFound(let name): "\(name) not found"
        case .failed(let message): message
        }
    }
}

/// The only boundary that launches processes. `ProcessRunner` is the real one, `FakeRunner` replays recordings.
public protocol CLIRunner: Sendable {
    /// Absolute path of an executable, or nil if it is not installed.
    func locate(_ executable: String) -> String?
    /// Streams output lines, then `.exit`. Cancelling the consuming task terminates the process.
    func run(_ command: Command) -> AsyncThrowingStream<RunEvent, Error>
}

public struct Collected: Sendable, Equatable {
    public var stdout = ""
    public var stderr = ""
    public var exitCode: Int32?
    public init(stdout: String = "", stderr: String = "", exitCode: Int32? = nil) {
        self.stdout = stdout
        self.stderr = stderr
        self.exitCode = exitCode
    }
}

extension CLIRunner {
    /// Runs to completion and gathers the output. Used by adapters that parse a whole result.
    public func collect(_ command: Command) async throws -> Collected {
        var out = Collected()
        for try await event in run(command) {
            switch event {
            case .stdout(let line): out.stdout += line + "\n"
            case .stderr(let line): out.stderr += line + "\n"
            case .exit(let code): out.exitCode = code
            }
        }
        return out
    }
}
