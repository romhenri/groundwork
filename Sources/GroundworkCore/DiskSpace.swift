import Foundation

/// Free space on the startup volume, from the system's volume resource values (no CLI needed).
public struct DiskSpace: Equatable, Sendable {
    public let free: Int64
    public let total: Int64
    /// Part of `free` that macOS frees by itself when space is needed (iCloud copies, snapshots, caches).
    public let purgeable: Int64

    public init(free: Int64, total: Int64, purgeable: Int64 = 0) {
        self.free = free
        self.total = total
        self.purgeable = purgeable
    }

    public var used: Int64 { total - free }

    public var usedFraction: Double { total > 0 ? Double(total - free) / Double(total) : 0 }
    /// The spec's warning line: more than 85% used.
    public var isLow: Bool { usedFraction > 0.85 }

    /// "Important usage" capacity counts purgeable space macOS would free on demand, matching Finder.
    public static func startup() -> DiskSpace? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity else { return nil }
        let strictlyFree = Int64(v.volumeAvailableCapacity ?? Int(free))
        return DiskSpace(free: free, total: Int64(total), purgeable: min(max(free - strictlyFree, 0), free))
    }
}
