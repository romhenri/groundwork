import GroundworkCore
import SwiftUI

/// Mole, the tool: who it is, then its storage commands to estimate and run.
struct MoleView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.isInstalled("mo") {
        case nil: ProgressView()
        case false?: MissingTool(tool: "mo")
        case true?:
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MoleHeader(version: model.tools.first { $0.name == "mo" }?.version)
                    EstimateList(title: "Commands", symbol: "terminal", entries: MoleTask.all.map(EstimateEntry.init))
                }
                .padding(16)
            }
        }
    }
}

private struct MoleHeader: View {
    let version: String?

    /// Mole's own banner, as `mo --help` prints it.
    private static let banner = #"""
     __  __       _
    |  \/  | ___ | | ___
    | |\/| |/ _ \| |/ _ \
    | |  | | (_) | |  __/
    |_|  |_|\___/|_|\___|
    """#

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            Text(Self.banner)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.clay)
                .fixedSize()
            VStack(alignment: .leading, spacing: 4) {
                Text("Mole").font(.largeTitle.bold())
                Text("Deep clean and optimize your Mac.").foregroundStyle(.secondary)
                if let version { Text(version).font(.mono(.callout)).foregroundStyle(.secondary) }
                HStack(spacing: 12) {
                    Link("mole.fit", destination: URL(string: "https://mole.fit")!)
                    Link("GitHub", destination: URL(string: "https://github.com/tw93/Mole")!)
                }
                .font(.callout)
                Text("GPL-3.0. Groundwork runs your installed `mo` as a separate process; it never bundles Mole.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Cache cleanups with each tool's own command, only for the tools that are installed.
struct CachesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            EstimateList(title: "Targeted cleanups", symbol: "scope",
                         entries: CleanupTarget.available(runner: model.console.runner).map(EstimateEntry.init))
                .padding(16)
        }
    }
}
