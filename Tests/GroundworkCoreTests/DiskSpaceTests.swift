import Testing
import GroundworkCore

@Test func warnsWhenMoreThanEightyFivePercentIsUsed() {
    #expect(DiskSpace(free: 14, total: 100).isLow)   // 86% used
    #expect(!DiskSpace(free: 15, total: 100).isLow)  // 85% used
    #expect(!DiskSpace(free: 40, total: 100).isLow)
    #expect(DiskSpace(free: 10, total: 100).usedFraction == 0.9)
}

@Test func readsTheStartupVolume() throws {
    let disk = try #require(DiskSpace.startup())
    #expect(disk.total > 0 && disk.free > 0 && disk.free < disk.total)
}

@Test func purgeableIsWhatMacOSCanFreeOnItsOwn() throws {
    let d = DiskSpace(free: 30, total: 100, purgeable: 8)
    #expect(d.used == 70)
    #expect(d.purgeable == 8)
    let startup = try #require(DiskSpace.startup())
    #expect(startup.purgeable >= 0 && startup.purgeable <= startup.free)
}
