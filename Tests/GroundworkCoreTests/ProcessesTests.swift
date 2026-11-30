import Testing
import GroundworkCore

// Shape of `ps -axm -o pid=,rss=,comm=` (RSS in KB), paths scrubbed.
private let sample = """
80972 374928 /Users/dev/.local/bin/claude
79510 339664 /Applications/WhatsApp.app/Contents/MacOS/WhatsApp
  538 250768 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
19278 220416 /Users/dev/.local/bin/claude
 1722 194880 /Applications/Notion.app/Contents/Frameworks/Notion Helper (Renderer).app/Contents/MacOS/Notion Helper (Renderer)
10448 151600 /Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/158.0/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)
  166  80000 /System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer
"""

@Test func groupsProcessesByProgramLargestFirst() {
    let groups = Processes.parse(sample)
    #expect(groups.map(\.name) == ["claude", "Google Chrome", "WhatsApp", "Notion", "WindowServer"])
    let chrome = groups[1]
    #expect(chrome.bytes == (250_768 + 151_600) * 1024)
    #expect(chrome.pids == [538, 10448])
    #expect(groups[0].pids.count == 2)
}

@MainActor @Test func loadsThroughTheConsoleQuietly() async throws {
    let console = Console(runner: FakeRunner([Processes.command: .init(stdout: sample + "\n")]))
    #expect(try await Processes.load(console: console).first?.name == "claude")
}
