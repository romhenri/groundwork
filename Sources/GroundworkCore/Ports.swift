import Foundation

public struct Listener: Identifiable, Equatable, Sendable {
    public let port: Int
    public let process: String
    public let pid: Int32
    public let user: String
    /// Bound addresses, e.g. "*", "127.0.0.1", "[::1]".
    public let addresses: [String]

    public init(port: Int, process: String, pid: Int32, user: String, addresses: [String]) {
        self.port = port
        self.process = process
        self.pid = pid
        self.user = user
        self.addresses = addresses
    }

    public var id: String { "\(pid):\(port)" }
    public var url: URL { URL(string: "http://localhost:\(port)")! }
}

/// Who listens on which TCP port, from lsof's field output (`+c 0` keeps full process names).
public enum Ports {
    public static let command = Command("lsof", "-nP", "-iTCP", "-sTCP:LISTEN", "+c", "0", "-F", "pcLn")

    @MainActor
    public static func load(console: Console) async throws -> [Listener] {
        let out = try await console.run(command, quiet: true)
        guard let code = out.exitCode else { throw CancellationError() }
        // lsof exits 1 with no output when nothing is listening.
        if code == 1, out.stdout.isEmpty { return [] }
        guard code == 0 else { throw CLIError.failed("`\(command.display)` exited with code \(code)") }
        return parse(out.stdout)
    }

    /// Fields: p<pid>, c<command>, L<login>, f<fd>, n<address:port>. One listener per process and port.
    public static func parse(_ text: String) -> [Listener] {
        var pid: Int32 = 0, process = "", user = ""
        var order: [String] = []
        var found: [String: Listener] = [:]
        for line in text.split(separator: "\n") {
            let value = String(line.dropFirst())
            switch line.first {
            case "p": pid = Int32(value) ?? 0
            case "c": process = value
            case "L": user = value
            case "n":
                guard let colon = value.lastIndex(of: ":"), let port = Int(value[value.index(after: colon)...]) else { continue }
                let host = String(value[..<colon])
                let key = "\(pid):\(port)"
                if let l = found[key] {
                    if !l.addresses.contains(host) {
                        found[key] = Listener(port: port, process: l.process, pid: pid, user: l.user, addresses: l.addresses + [host])
                    }
                } else {
                    order.append(key)
                    found[key] = Listener(port: port, process: process, pid: pid, user: user, addresses: [host])
                }
            default: continue
            }
        }
        return order.compactMap { found[$0] }.sorted { ($0.port, $0.pid) < ($1.port, $1.pid) }
    }

    /// Destructive: `kill <pid>` (SIGTERM, so the process can shut down cleanly).
    public static func stop(_ l: Listener) -> Action {
        let who = "\(l.process) (PID \(l.pid))"
        return Action(title: "Stop \(l.process)", command: Command("kill", "\(l.pid)"),
                      preview: PreviewStep(command: nil) { _ in Preview(items: ["\(who) on port \(l.port)"], message: "This stops \(who). Run?") },
                      summarize: { _, _ in "\(who) stopped." })
    }
}
