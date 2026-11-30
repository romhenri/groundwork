import Foundation

/// Quick maintenance from the menu bar: Homebrew cleanup, then Mole clean when Mole is installed.
/// Each still goes through its own preview and confirmation.
public func quickMaintenanceActions(moleInstalled: Bool) -> [Action] {
    [Brew.cleanup] + (moleInstalled ? [Mole.clean] : [])
}

/// A section of `mo clean --dry-run` and what it would recover.
public struct CleanupCategory: Equatable, Sendable, Identifiable {
    public let name: String
    public let bytes: Int64
    public let items: Int
    public init(name: String, bytes: Int64, items: Int) {
        self.name = name
        self.bytes = bytes
        self.items = items
    }
    public var id: String { name }
}

extension Mole {
    /// `mo clean` runs unattended when stdin is not a terminal (user-level caches, logs, leftovers).
    public static let clean = Action(
        title: String(localized: "Clean caches and logs"),
        command: Command("mo", "clean"),
        preview: PreviewStep(command: Command("mo", "clean", "--dry-run")) { out in
            let items = cleanItems(out.stdout).map(\.text)
            let total = firstMatch(#"Potential space: ([0-9.]+[KMGT]?B)\+?(?: · ([0-9,]+) items?)?"#, in: out.stdout)
            let count = (total?.count ?? 0) > 1 ? total![1] : "\(items.count)"
            let size = total.map { " (\(spaced($0[0])))" } ?? ""
            return Preview(items: items, message: String(localized: "This removes \(count) items\(size) of caches, logs and leftovers. Run?"))
        },
        summarize: { out, d in
            if let m = firstMatch(#"Removed: ([0-9.]+[KMGT]?B)"#, in: out.stdout) { return String(localized: "\(spaced(m[0])) freed in \(formatDuration(d)).") }
            return String(localized: "Cleanup finished in \(formatDuration(d)).")
        }
    )

    /// `mo purge` refuses to delete without a terminal unless given `--yes`; the dry-run preview is the confirmation.
    public static let purge = Action(
        title: String(localized: "Purge project artifacts"),
        command: Command("mo", "purge", "--yes"),
        preview: PreviewStep(command: Command("mo", "purge", "--dry-run")) { out in
            let items = out.stdout.split(separator: "\n").compactMap { line -> String? in
                guard let r = line.range(of: "[DRY RUN] "), let comma = line.range(of: ", ", options: .backwards) else { return nil }
                return "\(line[r.upperBound..<comma.lowerBound]) (\(line[comma.upperBound...]))"
            }
            let size = firstMatch(#"Would free approximately: ([0-9.]+[KMGT]?B)"#, in: out.stdout).map { " (\(spaced($0[0])))" } ?? ""
            return Preview(items: items, message: items.count == 1
                ? String(localized: "This removes 1 project artifact\(size). Run?")
                : String(localized: "This removes \(items.count) project artifacts\(size). Run?"))
        },
        summarize: { out, d in
            if let m = firstMatch(#"Estimated space freed: ([0-9.]+[KMGT]?B)"#, in: out.stdout) { return String(localized: "\(spaced(m[0])) freed in \(formatDuration(d)).") }
            return String(localized: "Purge finished in \(formatDuration(d)).")
        }
    )

    /// `mo installer` only removes through an interactive picker, so Groundwork previews and hands the real run
    /// to a terminal.
    public static let installerPreview = Command("mo", "installer", "--dry-run")
    public static let installerCommand = Command("mo", "installer")

    /// "Would remove 2 installers, free 812.40MB", or nil when there is nothing to remove.
    public static func installerSummary(_ text: String) -> String? {
        text.split(separator: "\n").first { $0.hasPrefix("Would remove ") }.map(String.init)
    }

    /// Sections of the clean preview with recoverable bytes, largest first; empty sections are left out.
    public static func categories(fromCleanPreview text: String) -> [CleanupCategory] {
        var order: [String] = []
        var totals: [String: (bytes: Int64, items: Int)] = [:]
        for item in cleanItems(text) {
            if totals[item.section] == nil { order.append(item.section) }
            totals[item.section, default: (0, 0)].bytes += item.bytes
            totals[item.section, default: (0, 0)].items += 1
        }
        return order.map { CleanupCategory(name: $0, bytes: totals[$0]!.bytes, items: totals[$0]!.items) }
            .sorted { $0.bytes > $1.bytes }
    }

    /// "  ○ User app cache · 17 items, 857.0MB dry" under "➤ User essentials". Skipped items are left out.
    static func cleanItems(_ text: String) -> [(section: String, text: String, bytes: Int64)] {
        var section = ""
        var items: [(String, String, Int64)] = []
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("➤ ") { section = String(line.dropFirst(2)); continue }
            guard line.hasPrefix("○ "), !line.contains("would skip") else { continue }
            var body = String(line.dropFirst(2))
            if body.hasSuffix(" dry") { body.removeLast(4) }
            items.append((section, body, firstMatch(#"([0-9.]+[KMGT]?B)"#, in: body).map { parseSize($0[0]) } ?? 0))
        }
        return items
    }
}

/// Mole and Homebrew print decimal sizes: "857.0MB" -> 857_000_000.
public func parseSize(_ s: String) -> Int64 {
    guard let unit = s.firstIndex(where: \.isLetter), let value = Double(s[..<unit]) else { return 0 }
    // Docker writes "kB"; Mole and Homebrew write "KB".
    let scale: Double = switch s[unit...].uppercased() { case "KB": 1e3; case "MB": 1e6; case "GB": 1e9; case "TB": 1e12; default: 1 }
    return Int64((value * scale).rounded())
}

/// "274.9 MB" in an English UI, "274,9 MB" in Portuguese, whatever the region.
public func formatBytes(_ bytes: Int64, locale: Locale = uiLocale) -> String {
    bytes.formatted(.byteCount(style: .file).locale(locale))
}

/// "5.05GB" -> "5.05 GB" ("5,05 GB" in a Portuguese UI), keeping the CLI's precision.
public func spaced(_ size: String, locale: Locale = uiLocale) -> String {
    guard let unit = size.firstIndex(where: \.isLetter), let value = Double(size[..<unit]) else { return size }
    let digits = size[..<unit].split(separator: ".").dropFirst().first?.count ?? 0
    return "\(value.formatted(.number.precision(.fractionLength(digits)).grouping(.never).locale(locale))) \(size[unit...])"
}

/// Capture groups of the first match, nil when there is none (unmatched optional groups are left out).
func firstMatch(_ pattern: String, in text: String) -> [String]? {
    guard let re = try? NSRegularExpression(pattern: pattern),
          let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
    return (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: text).map { String(text[$0]) } }
}
