import Testing
import GroundworkCore

@Test func cleanPreviewListsItemsAndTotal() throws {
    let preview = Mole.clean.preview!.build(Collected(stdout: try fixture("mo-clean-dry-run.txt"), exitCode: 0))
    #expect(preview.items.first == "User app cache · 17 items, 857.0MB")
    #expect(preview.items.contains("Homebrew cache · 353.0MB"))
    #expect(!preview.items.contains { $0.hasPrefix("Trash") }) // skipped, not cleaned
    #expect(preview.message == "This removes 448 items (5.05 GB) of caches, logs and leftovers. Run?")
}

@Test func cleanCategoriesSumWhatEachSectionWouldRecover() throws {
    let categories = Mole.categories(fromCleanPreview: try fixture("mo-clean-dry-run.txt"))
    #expect(categories.first { $0.name == "User essentials" } == CleanupCategory(name: "User essentials", bytes: 861_600_000, items: 2))
    #expect(categories.first { $0.name == "Browsers" }?.bytes == 1_444_000_000)
    #expect(!categories.contains { $0.name == "Cloud & Office" }) // nothing to clean
    #expect(categories.map(\.bytes) == categories.map(\.bytes).sorted(by: >))
}

@Test func cleanWithNothingToDoIsEmpty() {
    let text = "Clean Your Mac\n\n➤ User essentials\n  ✓ Nothing to clean\n\nPotential space: 0.00GB\n"
    #expect(Mole.clean.preview!.build(Collected(stdout: text, exitCode: 0)).items.isEmpty)
}

@Test func cleanSummaryReportsWhatMoleRemoved() throws {
    #expect(Mole.clean.summarize(Collected(stdout: try fixture("mo-clean.txt"), exitCode: 0), 14.2) == "4.80 GB freed in 14 s.")
}

@Test func purgePreviewAndSummary() throws {
    let purge = Mole.purge
    #expect(purge.command == Command("mo", "purge", "--yes"))
    #expect(purge.preview?.command == Command("mo", "purge", "--dry-run"))
    let preview = purge.preview!.build(Collected(stdout: try fixture("mo-purge-dry-run.txt"), exitCode: 0))
    #expect(preview.items == ["~/Work/ml-search/.venv (1.28GB)", "~/Dev/website/.next (126.5MB)", "~/Work/shop/backend/.venv (86.4MB)"])
    #expect(preview.message == "This removes 3 project artifacts (1.49 GB). Run?")
    #expect(purge.summarize(Collected(stdout: try fixture("mo-purge.txt"), exitCode: 0), 3) == "1.49 GB freed in 3.0 s.")
}

@Test func installerPreviewReadsMolesSummary() {
    #expect(Mole.installerSummary("✓ No installer files to clean\n") == nil)
    #expect(Mole.installerSummary("Would remove 2 installers, free 812.40MB\n") == "Would remove 2 installers, free 812.40MB")
}
