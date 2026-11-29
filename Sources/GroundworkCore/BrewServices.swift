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
        try parseServices(try await json(servicesCommand, console))
    }

    /// Sorted by name. brew prints nothing at all when there are no services.
    public static func parseServices(_ data: Data) throws -> [BrewService] {
        guard data.contains(where: { !Character(UnicodeScalar($0)).isWhitespace }) else { return [] }
        return try JSONDecoder().decode([BrewService].self, from: data).sorted { $0.name < $1.name }
    }

    public static func service(_ verb: ServiceVerb, _ s: BrewService) -> Action {
        let done = switch verb { case .start: "started"; case .stop: "stopped"; case .restart: "restarted" }
        return Action(title: "\(verb.rawValue.capitalized) \(s.name)", command: Command("brew", "services", verb.rawValue, s.name)) { _, _ in
            "\(s.name) \(done)."
        }
    }
}

/// One row of Local Services: a listening port, a brew service, or both when the service's PID owns the port.
public struct ServiceRow: Identifiable, Equatable, Sendable {
    public let listener: Listener?
    public let service: BrewService?

    public init(listener: Listener?, service: BrewService?) {
        self.listener = listener
        self.service = service
    }

    public var id: String { listener?.id ?? "service:\(service?.name ?? "")" }
}

/// Listeners first (by port, each joined to the brew service with the same PID), then services with no port.
public func mergeServices(listeners: [Listener], services: [BrewService]) -> [ServiceRow] {
    let byPid = Dictionary(services.compactMap { s in s.pid.map { ($0, s) } }, uniquingKeysWith: { a, _ in a })
    let rows = listeners.map { ServiceRow(listener: $0, service: byPid[$0.pid]) }
    let listening = Set(listeners.map(\.pid))
    let idle = services.filter { s in s.pid.map { !listening.contains($0) } ?? true }
    return rows + idle.map { ServiceRow(listener: nil, service: $0) }
}
