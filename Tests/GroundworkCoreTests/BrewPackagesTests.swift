import Foundation
import Testing
import GroundworkCore

private func data(_ name: String) throws -> Data { Data(try fixture(name).utf8) }

@Test func parsesInstalledFormulaeAndCasksWithOutdatedVersions() throws {
    let packages = try Brew.parsePackages(installed: data("brew-info-installed.json"), outdated: data("brew-outdated.json"))
    #expect(packages.filter { $0.kind == .formula }.count == 4)
    #expect(packages.filter { $0.kind == .cask }.count == 6)
    let autoconf = try #require(packages.first { $0.name == "autoconf" })
    #expect(autoconf.installedVersion == "2.72")
    #expect(autoconf.latestVersion == "2.73")
    #expect(autoconf.isOutdated)
    let cowsay = try #require(packages.first { $0.name == "cowsay" })
    #expect(!cowsay.isOutdated)
    let dbeaver = try #require(packages.first { $0.name == "dbeaver-community" })
    #expect(dbeaver.kind == .cask)
    #expect(dbeaver.installedVersion == "25.1.4")
    #expect(dbeaver.latestVersion == "26.2.5")
    #expect(packages.map(\.name) == packages.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
}

@Test func emptyInstallParsesToNoPackages() throws {
    let empty = Data(#"{"formulae":[],"casks":[]}"#.utf8)
    #expect(try Brew.parsePackages(installed: empty, outdated: empty).isEmpty)
}

@Test func caskWithLatestVersionIsNotOutdated() throws {
    let installed = Data(#"{"formulae":[],"casks":[{"token":"chromium","desc":null,"version":"latest","installed":"latest","outdated":false}]}"#.utf8)
    let p = try Brew.parsePackages(installed: installed, outdated: Data(#"{"formulae":[],"casks":[]}"#.utf8))
    #expect(p == [Package(name: "chromium", kind: .cask, summary: "", installedVersion: "latest")])
}

@MainActor @Test func loadReportsBrewFailure() async {
    let runner = FakeRunner([
        Brew.infoInstalled: .init(stderr: "Error: something broke\n", exitCode: 1),
        Brew.outdatedCommand: .init(stdout: #"{"formulae":[],"casks":[]}"#),
    ])
    await #expect(throws: BrewError.failed("`brew info --json=v2 --installed` exited with code 1: Error: something broke")) {
        try await Brew.loadPackages(console: Console(runner: runner))
    }
}

@Test func packageActionsTargetTheRightKind() {
    let node = Package(name: "node", kind: .formula, summary: "", installedVersion: "24.1.0", latestVersion: "24.2.0")
    let app = Package(name: "orbstack", kind: .cask, summary: "", installedVersion: "1.11")
    #expect(Brew.upgrade(node).command == Command("brew", "upgrade", "node"))
    #expect(Brew.upgrade(app).command == Command("brew", "upgrade", "--cask", "orbstack"))
    #expect(Brew.upgradeAll(count: 3).command == Command("brew", "upgrade"))
    #expect(Brew.install("jq").command == Command("brew", "install", "jq"))
    #expect(Brew.uninstall(app).command == Command("brew", "uninstall", "--cask", "orbstack"))
    #expect(!Brew.upgrade(node).isDestructive)
    #expect(Brew.uninstall(node).isDestructive)
    #expect(Brew.upgradeAll(count: 3).summarize(Collected(exitCode: 0), 42) == "3 packages updated in 42 s.")
    #expect(Brew.upgrade(node).summarize(Collected(exitCode: 0), 4) == "node updated in 4.0 s.")
}

@MainActor @Test func uninstallConfirmationNamesThePackageAndRunsOnlyAfterConfirm() async {
    let node = Package(name: "node", kind: .formula, summary: "", installedVersion: "24.1.0")
    let runner = FakeRunner([Command("brew", "uninstall", "node"): .init()])
    let flow = ActionFlow(Brew.uninstall(node), console: Console(runner: runner),
                          history: History(file: FileManager.default.temporaryDirectory.appendingPathComponent("gw-\(UUID()).json")))
    await flow.start()
    #expect(flow.phase == .confirm(Preview(items: ["node 24.1.0"], message: "This uninstalls node 24.1.0. Run?")))
    #expect(runner.executed.isEmpty)
    await flow.confirm()
    #expect(flow.phase == .finished("node uninstalled."))
}
