import Foundation
import Testing
import GroundworkCore

func fixture(_ name: String) throws -> String {
    let url = try #require(Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: nil))
    return try String(contentsOf: url, encoding: .utf8)
}

@Test func cleanupPreviewListsEveryItemAndTheTotal() throws {
    let preview = Brew.cleanup.preview!.build(Collected(stdout: try fixture("brew-cleanup-dry-run.txt"), exitCode: 0))
    #expect(preview.items.count == 6)
    #expect(preview.items[3] == "/opt/homebrew/Cellar/node/24.2.0 (2,709 files, 72.9MB)")
    #expect(preview.items[4] == "/opt/homebrew/bin/old-tool (broken link)")
    #expect(preview.message == "This removes 6 items (221.4 MB) from Homebrew. Run?")
}

@Test func cleanupPreviewWithNothingToCleanIsEmpty() {
    #expect(Brew.cleanup.preview!.build(Collected(stdout: "", exitCode: 0)).items.isEmpty)
}

@Test func cleanupSummaryReportsSpaceFreedAndTime() throws {
    let out = Collected(stdout: try fixture("brew-cleanup.txt"), exitCode: 0)
    #expect(Brew.cleanup.summarize(out, 14.2) == "221.4 MB freed in 14 s.")
    #expect(Brew.cleanup.summarize(Collected(stdout: "", exitCode: 0), 0.4) == "Homebrew cleanup finished in 0.4 s.")
}

@MainActor @Test func historySurvivesReload() {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("gw-\(UUID()).json")
    let record = RunRecord(title: "Clean up", command: "brew cleanup", started: Date(timeIntervalSince1970: 1_800_000_000),
                           duration: 2, exitCode: 0, summary: "1 GB freed in 2 s.", output: "ok\n")
    History(file: file).append(record)
    #expect(History(file: file).records == [record])
}
