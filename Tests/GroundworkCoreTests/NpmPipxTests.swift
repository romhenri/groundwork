import Foundation
import Testing
import GroundworkCore

private func data(_ name: String) throws -> Data { Data(try fixture(name).utf8) }

@Test func parsesGlobalNpmPackagesWithOutdatedVersions() throws {
    let packages = try Npm.parsePackages(list: data("npm-ls-global.json"), outdated: data("npm-outdated-global.json"))
    #expect(packages.map(\.name) == ["corepack", "npm"])
    #expect(packages.allSatisfy { $0.kind == .npm })
    let npm = try #require(packages.last)
    #expect(npm.installedVersion == "10.9.3")
    #expect(npm.latestVersion == "11.21.3")
}

@Test func emptyNpmOutdatedMeansEverythingIsCurrent() throws {
    let packages = try Npm.parsePackages(list: data("npm-ls-global.json"), outdated: Data())
    #expect(packages.allSatisfy { !$0.isOutdated })
}

@MainActor @Test func npmOutdatedExitingOneIsNotAnError() async throws {
    // `npm outdated` exits 1 whenever something is outdated.
    let console = Console(runner: FakeRunner([
        Npm.listCommand: .init(stdout: try fixture("npm-ls-global.json")),
        Npm.outdatedCommand: .init(stdout: try fixture("npm-outdated-global.json"), exitCode: 1),
    ]))
    #expect(try await Npm.loadPackages(console: console).filter(\.isOutdated).count == 2)
}

@Test func parsesPipxApps() throws {
    let packages = try Pipx.parsePackages(data("pipx-list.json"))
    #expect(packages == [
        Package(name: "black", kind: .pipx, summary: "", installedVersion: "24.10.0"),
        Package(name: "httpie", kind: .pipx, summary: "", installedVersion: "3.2.4"),
    ])
    #expect(try Pipx.parsePackages(Data(#"{"pipx_spec_version":"0.1","venvs":{}}"#.utf8)).isEmpty)
}

@Test func packageActionsUseEachManagersOwnCommands() {
    let npm = Package(name: "typescript", kind: .npm, summary: "", installedVersion: "5.4.0", latestVersion: "5.6.0")
    let pipx = Package(name: "black", kind: .pipx, summary: "", installedVersion: "24.10.0")
    #expect(Packages.upgrade(npm).command == Command("npm", "install", "-g", "typescript@latest"))
    #expect(Packages.uninstall(npm).command == Command("npm", "uninstall", "-g", "typescript"))
    #expect(Packages.upgrade(pipx).command == Command("pipx", "upgrade", "black"))
    #expect(Packages.uninstall(pipx).command == Command("pipx", "uninstall", "black"))
    #expect(Packages.uninstall(pipx).isDestructive)
    #expect(Npm.updateAll(count: 2).command == Command("npm", "update", "-g"))
    #expect(Pipx.upgradeAll.command == Command("pipx", "upgrade-all"))
    let formula = Package(name: "node", kind: .formula, summary: "", installedVersion: "24.1.0")
    #expect(Packages.upgrade(formula).command == Command("brew", "upgrade", "node"))
}

@Test func npmAndPipxInstallThroughBrew() {
    #expect(installAction(for: "pipx")?.command == Command("brew", "install", "pipx"))
    #expect(installAction(for: "npm")?.command == Command("brew", "install", "node"))
    #expect(requiredTools == ["brew", "mo", "npm", "pipx"])
}
