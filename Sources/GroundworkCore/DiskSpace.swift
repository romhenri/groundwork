import Foundation

/// Free space on the startup volume, from the system's volume resource values (no CLI needed).
public struct DiskSpace: Equatable, Sendable {
    public let free: Int64
    public let total: Int64

    public init(free: Int64, total: Int64) {
        self.free = free
        self.total = total
    }

    public var usedFraction: Double { total > 0 ? Double(total - free) / Double(total) : 0 }
    /// The spec's warning line: more than 85% used.
    public var isLow: Bool { usedFraction > 0.85 }

    /// "Important usage" capacity counts purgeable space macOS would free on demand, matching Finder.
    public static func startup() -> DiskSpace? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity else { return nil }
        return DiskSpace(free: free, total: Int64(total))
    }
}
