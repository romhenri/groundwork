import AppKit
import GroundworkCore
import SwiftUI

/// The sheet every action goes through: exact command, preview and confirmation when destructive,
/// progress while output streams to the Console, then the summary.
/// With `runInBackground` the sheet closes on Run, and whoever opened it shows the progress and summary.
struct ActionSheet: View {
    let flow: ActionFlow
    var runInBackground: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    /// The preview or run in progress, so Stop cancels this action only.
    @State private var work: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(flow.action.title).font(.title3.bold())
            CommandBox(text: flow.action.commands.map(\.display).joined(separator: "\n"))
            if let dryRun = flow.action.preview?.command, flow.phase == .ready || flow.phase == .previewing {
                Text("Preview first with `\(dryRun.display)`, nothing is deleted until you confirm.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            phaseContent
        }
        .padding(20)
        .frame(width: 520)
    }

    @ViewBuilder private var phaseContent: some View {
        switch flow.phase {
        case .ready:
            buttons {
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(flow.action.isDestructive ? "Preview" : "Run") {
                    if flow.action.isDestructive { work = Task { await flow.start() } } else { run() }
                }
                .keyboardShortcut(.defaultAction)
            }
        case .previewing, .running:
            HStack {
                ProgressView().controlSize(.small)
                Text(flow.phase == .previewing ? "Previewing…" : "Running… see live output in the Console.")
                    .foregroundStyle(.secondary)
            }
            buttons { Button("Stop", role: .cancel) { work?.cancel() }.keyboardShortcut(.cancelAction) }
        case .confirm(let preview):
            Text(preview.message)
            List(preview.items, id: \.self) { Text($0).font(.mono(.caption)).lineLimit(1).truncationMode(.middle) }
                .frame(height: min(CGFloat(preview.items.count) * 22 + 12, 220))
                .listStyle(.bordered)
            buttons {
                Button("Cancel", role: .cancel) { flow.decline(); dismiss() }.keyboardShortcut(.cancelAction)
                Button("Run", role: .destructive) { run() }
                    .keyboardShortcut(.defaultAction).tint(.danger)
            }
        case .finished(let summary):
            // Dry-run actions (brew cleanup, mo clean, mo purge) are the ones that free space.
            FinishedBanner(summary: summary, freedSpace: flow.action.preview?.command != nil)
            buttons { Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        case .failed(let message):
            Label(message, systemImage: "xmark.octagon.fill").foregroundStyle(Color.danger)
            buttons { Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        case .cancelled:
            Label("Cancelled.", systemImage: "stop.circle").foregroundStyle(Color.warning)
            buttons { Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
    }

    private func run() {
        if let runInBackground {
            runInBackground()
            dismiss()
        } else {
            work = Task { await flow.run() }
        }
    }

    private func buttons(@ViewBuilder _ content: () -> some View) -> some View {
        HStack { Spacer(); content() }
    }
}

/// The exact command, selectable and copyable.
struct CommandBox: View {
    let text: String

    init(command: Command) { text = command.display }
    init(text: String) { self.text = text }

    var body: some View {
        HStack {
            Text(text).font(.mono()).textSelection(.enabled)
            Spacer()
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            } label: { Image(systemName: "doc.on.doc") }
            .buttonStyle(.borderless)
            .help("Copy command")
        }
        .padding(10)
        .background(Color.consoleBackground, in: RoundedRectangle(cornerRadius: 6))
        .foregroundStyle(Color.commandText)
    }
}

/// The summary; after a cleanup a bar empties and the text counts in, unless Reduce Motion is on.
private struct FinishedBanner: View {
    let summary: String
    let freedSpace: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fill = 1.0
    @State private var shown = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if freedSpace {
                ProgressView(value: fill).tint(.success)
            }
            Label(freedSpace ? shown : summary, systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color.success)
                .contentTransition(.numericText())
        }
        .onAppear {
            guard freedSpace else { return }
            if reduceMotion { fill = 0; shown = summary; return }
            shown = summary.replacingOccurrences(of: #"[0-9][0-9.,]*"#, with: "0", options: .regularExpression)
            withAnimation(.easeOut(duration: 0.9)) {
                fill = 0
                shown = summary
            }
        }
    }
}
