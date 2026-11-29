import Foundation

/// Homebrew adapter: the commands Groundwork runs and how their output is read.
public enum Brew {
    /// `brew cleanup`, previewed with `--dry-run`.
    public static let cleanup = Action(
        title: "Clean up Homebrew",
        command: Command("brew", "cleanup"),
        preview: PreviewStep(command: Command("brew", "cleanup", "--dry-run")) { out in
            let items = out.stdout.split(separator: "\n").compactMap(cleanupItem)
            let total = approximate(in: out.stdout, verb: "would free")
            let size = total.map { " (\($0))" } ?? ""
            return Preview(items: items, message: "This removes \(items.count) \(items.count == 1 ? "item" : "items")\(size) from Homebrew. Run?")
        },
        summarize: { out, duration in
            if let freed = approximate(in: out.stdout, verb: "has freed") { return "\(freed) freed in \(formatDuration(duration))." }
            return "Homebrew cleanup finished in \(formatDuration(duration))."
        }
    )

    /// "Would remove: /path (12.3MB)" -> "/path (12.3MB)"; "Would remove (broken link): /path" -> "/path (broken link)".
    static func cleanupItem(_ line: Substring) -> String? {
        guard line.hasPrefix("Would remove") else { return nil }
        if line.hasPrefix("Would remove: ") { return String(line.dropFirst("Would remove: ".count)) }
        guard let open = line.firstIndex(of: "("), let close = line.firstIndex(of: ")"), open < close,
              let colon = line[close...].firstIndex(of: ":") else { return nil }
        let reason = line[line.index(after: open)..<close]
        return line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces) + " (\(reason))"
    }

    /// Reads "... would free approximately 221.4MB of disk space." as "221.4 MB".
    static func approximate(in text: String, verb: String) -> String? {
        guard let r = text.range(of: "\(verb) approximately ") else { return nil }
        let size = text[r.upperBound...].prefix { !$0.isWhitespace }
        guard let unit = size.firstIndex(where: \.isLetter) else { return String(size) }
        return "\(size[..<unit]) \(size[unit...])"
    }
}

/// "0.4 s" under ten seconds, "14 s" above.
public func formatDuration(_ seconds: TimeInterval) -> String {
    seconds < 10 ? String(format: "%.1f s", seconds) : String(format: "%.0f s", seconds)
}
