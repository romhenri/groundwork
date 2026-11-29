import GroundworkCore
import SwiftUI

/// Collapsible terminal-style panel with the live output of every command Groundwork runs.
struct ConsolePanel: View {
    let console: Console
    @Binding var open: Bool

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Button { open.toggle() } label: {
                    Label("Console", systemImage: open ? "chevron.down" : "chevron.up")
                }
                .buttonStyle(.borderless)
                if console.isRunning { ProgressView().controlSize(.mini) }
                Spacer()
                if console.isRunning {
                    Button("Cancel", role: .cancel) { console.cancelAll() }.buttonStyle(.borderless)
                }
                Button("Clear") { console.clear() }.buttonStyle(.borderless).disabled(console.sessions.isEmpty)
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            if open {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(console.sessions) { session in
                                SessionView(session: session)
                            }
                            Color.clear.frame(height: 1).id("end")
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onChange(of: console.sessions.last?.lines.count) { proxy.scrollTo("end") }
                }
                .frame(height: 200)
                .background(Color.consoleBackground)
                .environment(\.colorScheme, .dark)
            }
        }
    }
}

private struct SessionView: View {
    let session: Console.Session

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Text("$ " + session.command.display).foregroundStyle(Color.clay)
                Spacer()
                status
            }
            ForEach(session.lines) { line in
                Text(line.text).foregroundStyle(line.isError ? Color.danger : Color.primary.opacity(0.85))
            }
        }
        .font(.mono(.caption))
        .textSelection(.enabled)
        .padding(.bottom, 6)
    }

    @ViewBuilder private var status: some View {
        switch session.state {
        case .running: ProgressView().controlSize(.mini)
        case .exited(0): Text(String(format: "%.1f s", session.duration)).foregroundStyle(.secondary)
        case .exited(let code): Text("exit \(code)").foregroundStyle(Color.danger)
        case .failed(let message): Text(message).foregroundStyle(Color.danger)
        case .cancelled: Text("cancelled").foregroundStyle(Color.warning)
        }
    }
}
