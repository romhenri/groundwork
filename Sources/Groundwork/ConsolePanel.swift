import GroundworkCore
import SwiftUI

/// Collapsible terminal-style panel with the live output of every command Groundwork runs.
struct ConsolePanel: View {
    let console: Console
    let history: History
    @Binding var open: Bool
    @State private var showHistory = false

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Button { open.toggle() } label: {
                    Label("Console", systemImage: open ? "chevron.down" : "chevron.up")
                }
                .buttonStyle(.borderless)
                // Spinner and Cancel sit together and are always laid out, only shown while running,
                // so the header never shifts.
                Group {
                    ProgressView().controlSize(.mini)
                    Button("Cancel", role: .cancel) { console.cancelAll() }.buttonStyle(.borderless)
                }
                .opacity(console.isRunning ? 1 : 0).disabled(!console.isRunning)
                Spacer()
                Picker("", selection: $showHistory) {
                    Text("Output").tag(false)
                    Text("History").tag(true)
                }
                .pickerStyle(.segmented).fixedSize().labelsHidden()
                Button("Clear") { console.clear() }.buttonStyle(.borderless).disabled(console.sessions.isEmpty)
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            if open && showHistory {
                HistoryList(history: history)
                    .frame(height: 200)
                    .background(Color.consoleBackground)
            } else if open {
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
            }
        }
    }
}

private struct SessionView: View {
    let session: Console.Session

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Text("$ " + session.command.display).foregroundStyle(Color.commandText)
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

/// Past runs, newest first. Selecting one shows its full output.
private struct HistoryList: View {
    let history: History
    @State private var selected: RunRecord.ID?

    var body: some View {
        HSplitView {
            List(history.records.reversed(), selection: $selected) { record in
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.command).font(.mono(.caption)).foregroundStyle(Color.commandText)
                    HStack {
                        Text(record.summary)
                        Spacer()
                        Text(record.started, format: .dateTime.day().month().hour().minute())
                    }
                    .font(.caption).foregroundStyle(record.exitCode == 0 ? Color.secondary : Color.danger)
                }
            }
            .scrollContentBackground(.hidden)
            .frame(minWidth: 260)
            ScrollView {
                Text(history.records.first { $0.id == selected }?.output ?? String(localized: "Select a run to see its output."))
                    .font(.mono(.caption)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
        }
    }
}
