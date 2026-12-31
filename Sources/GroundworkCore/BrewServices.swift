import Foundation

public struct BrewService: Identifiable, Equatable, Sendable, Decodable {
    /// Values of `status` in `brew services info --json`.
    public enum Status: String, Sendable, Decodable {
        case started, notLoaded = "none", stopped, scheduled, error, unknown, other
    }

    public let name: String
    public let status: Status
    public let pid: Int32?

    public init(name: String, status: Status, pid: Int32?) {
        self.name = name
        self.status = status
        self.pid = pid
    }

    public var id: String { name }
    public var isRunning: Bool { status == .started }
}

extension Brew {
    /// `info` rather than `list`: only `info` includes the PID, which links a service to its port.
    public static let servicesCommand = Command("brew", "services", "info", "--all", "--json")

    public enum ServiceVerb: String, Sendable { case start, stop, restart }

    @MainActor
    public static func loadServices(console: Console) async throws -> [BrewService] {
        try parseServices(try await console.query(servicesCommand))
    }

    /// Sorted by name. brew prints nothing at all when there are no services.
    public static func parseServices(_ data: Data) throws -> [BrewService] {
        guard !isBlank(data) else { return [] }
        return try JSONDecoder().decode([BrewService].self, from: data).sorted { $0.name < $1.name }
    }

    public static func service(_ verb: ServiceVerb, _ s: BrewService) -> Action {
        let (title, done) = switch verb {
        case .start: (String(localized: "Start \(s.name)"), String(localized: "\(s.name) started."))
        case .stop: (String(localized: "Stop \(s.name)"), String(localized: "\(s.name) stopped."))
        case .restart: (String(localized: "Restart \(s.name)"), String(localized: "\(s.name) restarted."))
        }
        return Action(title: title, command: Command("brew", "services", verb.rawValue, s.name)) { _, _ in done }
    }
}

/// One row of Local Services: a listening port, a brew service, or both when the service's PID owns the port.
public struct ServiceRow: Identifiable, Equatable, Sendable {
    public let listener: Listener?
    public let service: BrewService?
    /// Name of the person's project this process runs, e.g. "shop/front"; nil for everything else.
    public let project: String?

    public init(listener: Listener?, service: BrewService?, project: String? = nil) {
        self.listener = listener
        self.service = service
        self.project = project
    }

    public var id: String { listener?.id ?? "service:\(service?.name ?? "")" }
}

/// What the Overview counts as running: every listening port, plus running brew services that hold no port.
public func runningServiceCount(listeners: [Listener], services: [BrewService]) -> Int {
    mergeServices(listeners: listeners, services: services).filter { $0.listener != nil || $0.service?.isRunning == true }.count
}

/// Listeners first (by port, each joined to the brew service with the same PID), then services with no port.
/// `projects` names the person's own apps by PID, from `Ports.localServices`.
public func mergeServices(listeners: [Listener], services: [BrewService], projects: [Int32: String] = [:]) -> [ServiceRow] {
    let byPid = Dictionary(services.compactMap { s in s.pid.map { ($0, s) } }, uniquingKeysWith: { a, _ in a })
    let rows = listeners.map { ServiceRow(listener: $0, service: byPid[$0.pid], project: projects[$0.pid]) }
    let listening = Set(listeners.map(\.pid))
    let idle = services.filter { s in s.pid.map { !listening.contains($0) } ?? true }
    return rows + idle.map { ServiceRow(listener: nil, service: $0) }
}
