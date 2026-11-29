import Foundation
import Testing
import GroundworkCore

@Test func parsesServicesWithStatusAndPid() throws {
    let services = try Brew.parseServices(Data(try fixture("brew-services-info.json").utf8))
    #expect(services.map(\.name) == ["certbot", "nginx", "postgresql@17", "redis"])
    let pg = try #require(services.first { $0.name == "postgresql@17" })
    #expect(pg.status == .started)
    #expect(pg.pid == 97)
    #expect(services.first { $0.name == "nginx" }?.status == .error)
    #expect(services.first { $0.name == "redis" }?.status == .notLoaded)
    #expect(services.first { $0.name == "certbot" }?.status == .scheduled)
}

@Test func noServicesPrintsNothingAndParsesToEmpty() throws {
    #expect(try Brew.parseServices(Data()).isEmpty)
    #expect(try Brew.parseServices(Data("[]".utf8)).isEmpty)
}

@Test func serviceActionsUseBrewServices() {
    let pg = BrewService(name: "postgresql@17", status: .started, pid: 97)
    #expect(Brew.service(.restart, pg).command == Command("brew", "services", "restart", "postgresql@17"))
    #expect(Brew.service(.stop, pg).summarize(Collected(exitCode: 0), 1) == "postgresql@17 stopped.")
    #expect(!Brew.service(.stop, pg).isDestructive)
}

@Test func mergeJoinsServiceAndPortByPid() {
    let pg = BrewService(name: "postgresql@17", status: .started, pid: 97)
    let redis = BrewService(name: "redis", status: .notLoaded, pid: nil)
    let pgPort = Listener(port: 5432, process: "postgres", pid: 97, user: "dev", addresses: ["127.0.0.1", "[::1]"])
    let node = Listener(port: 3000, process: "node", pid: 12, user: "dev", addresses: ["*"])
    let rows = mergeServices(listeners: [node, pgPort], services: [pg, redis])
    #expect(rows == [
        ServiceRow(listener: node, service: nil),
        ServiceRow(listener: pgPort, service: pg),
        ServiceRow(listener: nil, service: redis),
    ])
}
