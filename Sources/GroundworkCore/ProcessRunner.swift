import Foundation

/// Runs real CLIs with `Process`. Binaries are looked up in Homebrew's prefixes (Apple Silicon, then Intel),
/// the system paths, then where language toolchains install per user. That same list becomes the child's PATH
/// so tools like brew find their helpers.
public struct ProcessRunner: CLIRunner {
    public static let searchPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        + [".local/bin", ".cargo/bin", "go/bin", ".bun/bin", ".deno/bin", ".docker/bin", ".orbstack/bin"].map { NSHomeDirectory() + "/" + $0 }

    public init() {}

    public func locate(_ executable: String) -> String? {
        if executable.hasPrefix("/") { return FileManager.default.isExecutableFile(atPath: executable) ? executable : nil }
        return Self.searchPaths.map { "\($0)/\(executable)" }.first(where: FileManager.default.isExecutableFile)
    }

    public func run(_ command: Command) -> AsyncThrowingStream<RunEvent, Error> {
        AsyncThrowingStream { continuation in
            guard let path = locate(command.executable) else {
                continuation.finish(throwing: CLIError.notFound(command.executable))
                return
            }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = command.arguments
            var env = ProcessInfo.processInfo.environment
            // A tool added by its full path may need its neighbours, like the node next to an nvm-installed CLI.
            let folder = (path as NSString).deletingLastPathComponent
            env["PATH"] = (Self.searchPaths + (Self.searchPaths.contains(folder) ? [] : [folder])).joined(separator: ":")
            process.environment = env
            process.standardInput = FileHandle.nullDevice
            let out = LineSplitter(pipe: Pipe()) { continuation.yield(.stdout($0)) }
            let err = LineSplitter(pipe: Pipe()) { continuation.yield(.stderr($0)) }
            process.standardOutput = out.pipe
            process.standardError = err.pipe
            process.terminationHandler = { p in
                out.drain()
                err.drain()
                continuation.yield(.exit(p.terminationStatus))
                continuation.finish()
            }
            continuation.onTermination = { reason in
                if case .cancelled = reason, process.isRunning { process.terminate() }
            }
            do { try process.run() } catch { continuation.finish(throwing: error) }
        }
    }
}

/// Turns a pipe's byte stream into lines. Partial lines wait in the buffer until their newline (or EOF) arrives.
private final class LineSplitter: @unchecked Sendable {
    let pipe: Pipe
    private let emit: @Sendable (String) -> Void
    private let lock = NSLock()
    private var buffer = Data()

    init(pipe: Pipe, emit: @escaping @Sendable (String) -> Void) {
        self.pipe = pipe
        self.emit = emit
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            self?.feed(handle.availableData)
        }
    }

    /// Called after the process exits: reads what is left and flushes a trailing line without newline.
    func drain() {
        pipe.fileHandleForReading.readabilityHandler = nil
        feed(pipe.fileHandleForReading.readDataToEndOfFile())
        lock.lock()
        defer { lock.unlock() }
        if !buffer.isEmpty { emit(String(decoding: buffer, as: UTF8.self)) }
        buffer = Data()
    }

    private func feed(_ data: Data) {
        guard !data.isEmpty else { return }
        // Emitting under the lock keeps lines in order when the handler and drain() overlap.
        lock.lock()
        defer { lock.unlock() }
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 0x0A) {
            emit(String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self))
            buffer.removeSubrange(buffer.startIndex...nl)
        }
    }
}
