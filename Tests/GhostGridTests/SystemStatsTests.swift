import Testing
@testable import GhostGridCore

/// The footer's CPU, memory and network figures: the arithmetic on two
/// samples of the system's counters, and how they are written.
struct SystemStatsTests {
    @Test func cpuIsTheBusyShareBetweenSamples() {
        let old = CPUTicks(user: 100, system: 50, idle: 800, nice: 50)
        let new = CPUTicks(user: 130, system: 60, idle: 850, nice: 60)
        // 50 busy ticks of 100.
        #expect(SystemStats.cpuPercent(from: old, to: new) == 50)
    }

    @Test func cpuNeedsTimeToPass() {
        let ticks = CPUTicks(busy: 10, total: 100)
        #expect(SystemStats.cpuPercent(from: ticks, to: ticks) == nil)
        #expect(SystemStats.cpuPercent(from: ticks, to: CPUTicks(busy: 5, total: 50)) == nil)
    }

    @Test func countersThatWrapAt32BitsStillCount() {
        let nearTop: UInt64 = (1 << 32) - 100
        #expect(SystemStats.counterDelta(from: nearTop, to: 50) == 150)
        #expect(SystemStats.counterDelta(from: 1000, to: 1500) == 500)
        // Past 32 bits a drop is a reset, not a wrap.
        #expect(SystemStats.counterDelta(from: 1 << 40, to: 10) == 0)
    }

    @Test func networkRateSumsInterfacesInBothSamples() throws {
        let old = [
            "en0": NetworkCounters(received: 1000, sent: 100),
            "en1": NetworkCounters(received: 0, sent: 0),
        ]
        let new = [
            "en0": NetworkCounters(received: 5000, sent: 500),
            "en1": NetworkCounters(received: 2000, sent: 300),
            "en5": NetworkCounters(received: 1_000_000, sent: 1_000_000),
        ]
        let rate = try #require(SystemStats.networkRate(from: old, to: new, seconds: 2))
        #expect(rate == NetworkCounters(received: 3000, sent: 350))
        #expect(SystemStats.networkRate(from: old, to: new, seconds: 0) == nil)
    }

    @Test func countsOnlyPhysicalInterfaces() {
        #expect(SystemStats.countsInterface("en0"))
        #expect(SystemStats.countsInterface("en12"))
        for name in ["lo0", "utun3", "awdl0", "llw0", "bridge0", "gif0", "anpi0"] {
            #expect(!SystemStats.countsInterface(name), "\(name)")
        }
    }

    @Test func formatsPercent() {
        #expect(FooterFormat.percent(23.4) == "23%")
        #expect(FooterFormat.percent(99.6) == "100%")
    }

    @Test func formatsMemory() {
        let gib: UInt64 = 1 << 30
        #expect(FooterFormat.memory(used: gib * 112 / 10, total: gib * 16) == "11.2/16 GB")
        #expect(FooterFormat.memory(used: gib / 2, total: gib * 8) == "0.5/8 GB")
    }

    @Test func formatsRates() {
        #expect(FooterFormat.rate(0) == "0 KB/s")
        #expect(FooterFormat.rate(340 * 1024) == "340 KB/s")
        #expect(FooterFormat.rate(1_258_291) == "1.2 MB/s")
        #expect(FooterFormat.rate(12 * 1024 * 1024) == "12 MB/s")
        #expect(FooterFormat.rate(1_181_116_006) == "1.1 GB/s")
    }
}
