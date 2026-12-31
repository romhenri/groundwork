import GroundworkCore
import SwiftUI

/// Docker, the tool: who it is, then its cleanup (the same one Targeted cleanups lists).
struct DockerView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.isInstalled("docker") {
        case nil: ProgressView()
        case false?: MissingTool(tool: "docker")
        case true?:
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    EstimateList(title: "Commands", symbol: "terminal",
                                 entries: CleanupTarget.all.filter { $0.tool == "docker" }.map(EstimateEntry.init))
                }
                .padding(16)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Docker").font(.largeTitle.bold())
            Text("Build and run containers on your Mac.").foregroundStyle(.secondary)
            if let version = model.tools.first(where: { $0.name == "docker" })?.version {
                Text(version).font(.mono(.callout)).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                Link("docker.com", destination: URL(string: "https://www.docker.com")!)
                Link("GitHub", destination: URL(string: "https://github.com/docker/cli")!)
            }
            .font(.callout)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
    }
}
