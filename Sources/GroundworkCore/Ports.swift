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

/// How crowded the Mac is with the person's own services: more than 3 is a warning, more than 6 is critical.
public enum LocalServicesLoad: Equatable, Sendable {
    case normal, warning, critical

    public init(count: Int) {
        self = count > 6 ? .critical : count > 3 ? .warning : .normal
    }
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
        guard code == 0 else { throw CLIError.failed(String(localized: "`\(command.display)` exited with code \(String(code))")) }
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

    public static func foldersCommand(pids: [Int32]) -> Command {
        Command("lsof", "-a", "-d", "cwd", "-p", pids.map(String.init).joined(separator: ","), "-F", "pn")
    }

    /// PIDs of the person's own apps (a front end, a back end...): processes started from a project folder.
    /// brew services are left out, whatever folder they run in.
    @MainActor
    public static func localServices(among listeners: [Listener], services: [BrewService], home: String = NSHomeDirectory(),
                                     console: Console) async throws -> Set<Int32> {
        let pids = Set(listeners.map(\.pid)).subtracting(services.compactMap(\.pid)).sorted()
        guard !pids.isEmpty else { return [] }
        // lsof exits 1 when any PID is gone or unreadable, and still reports the others.
        let out = try await console.run(foldersCommand(pids: pids), quiet: true)
        guard out.exitCode != nil else { throw CancellationError() }
        return Set(parseFolders(out.stdout).filter { isProjectFolder($0.value, home: home) }.keys)
    }

    /// Fields: p<pid>, f<fd>, n<working directory>.
    static func parseFolders(_ text: String) -> [Int32: String] {
        var pid: Int32 = 0
        var folders: [Int32: String] = [:]
        for line in text.split(separator: "\n") {
            switch line.first {
            case "p": pid = Int32(line.dropFirst()) ?? 0
            case "n": folders[pid] = String(line.dropFirst())
            default: continue
            }
        }
        return folders
    }

    /// Below the home folder, but not in ~/Library or a hidden folder, where installed apps and tools keep their data.
    /// System daemons and apps opened from Finder run in "/".
    static func isProjectFolder(_ path: String, home: String) -> Bool {
        guard path.hasPrefix(home + "/"), let top = path.dropFirst(home.count + 1).split(separator: "/").first else { return false }
        return top != "Library" && !top.hasPrefix(".")
    }

    /// Destructive: `kill <pid>` (SIGTERM, so the process can shut down cleanly).
    public static func stop(_ l: Listener) -> Action {
        let who = String(localized: "\(l.process) (PID \(String(l.pid)))")
        return Action(title: String(localized: "Stop \(l.process)"), command: Command("kill", "\(l.pid)"),
                      preview: PreviewStep(command: nil) { _ in Preview(items: [String(localized: "\(who) on port \(String(l.port))")], message: String(localized: "This stops \(who). Run?")) },
                      summarize: { _, _ in String(localized: "\(who) stopped.") })
    }
}
