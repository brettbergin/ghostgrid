import Foundation

/// The footer's system stats (CPU, memory, network): the arithmetic on two
/// samples of the system's counters, and how each value is written. The
/// sampling itself (Mach host statistics, getifaddrs) lives in the app.

/// CPU time since boot, in ticks, summed over every core.
public struct CPUTicks: Equatable, Sendable {
    /// User, system and nice time.
    public var busy: UInt64
    /// Busy plus idle time.
    public var total: UInt64

    public init(busy: UInt64, total: UInt64) {
        self.busy = busy
        self.total = total
    }

    /// From host_cpu_load_info's user, system, idle and nice ticks.
    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        busy = user + system + nice
        total = busy + idle
    }
}

/// Bytes an interface has received and sent since it came up.
public struct NetworkCounters: Equatable, Sendable {
    public var received: UInt64
    public var sent: UInt64

    public init(received: UInt64, sent: UInt64) {
        self.received = received
        self.sent = sent
    }
}

public enum SystemStats {
    /// The share of CPU time spent busy between two samples, 0-100; nil
    /// when no time passed (or the counters went backwards).
    public static func cpuPercent(from old: CPUTicks, to new: CPUTicks) -> Double? {
        guard new.total > old.total, new.busy >= old.busy else { return nil }
        let percent = Double(new.busy - old.busy) / Double(new.total - old.total) * 100
        return min(max(percent, 0), 100)
    }

    /// How far a byte counter moved. macOS keeps an interface's counters
    /// in 32 bits, so a counter below its old value wrapped once; one that
    /// was already past 32 bits and went down was reset (counts as 0).
    public static func counterDelta(from old: UInt64, to new: UInt64) -> UInt64 {
        if new >= old { return new - old }
        let wrap: UInt64 = 1 << 32
        return old < wrap ? new + wrap - old : 0
    }

    /// Bytes per second received and sent, over the interfaces in both
    /// samples (one that came or went in between is left out).
    public static func networkRate(
        from old: [String: NetworkCounters], to new: [String: NetworkCounters], seconds: Double,
    ) -> NetworkCounters? {
        guard seconds > 0 else { return nil }
        var received: UInt64 = 0
        var sent: UInt64 = 0
        for (name, now) in new {
            guard let before = old[name] else { continue }
            received += counterDelta(from: before.received, to: now.received)
            sent += counterDelta(from: before.sent, to: now.sent)
        }
        return NetworkCounters(
            received: UInt64((Double(received) / seconds).rounded()),
            sent: UInt64((Double(sent) / seconds).rounded()),
        )
    }

    /// The interfaces whose traffic the footer counts: Wi-Fi, Ethernet and
    /// Thunderbolt (en0, en1, ...). Loopback, VPN tunnels (utun), AirDrop
    /// (awdl, llw) and bridges carry traffic already counted on en* or
    /// none that leaves the Mac.
    public static func countsInterface(_ name: String) -> Bool {
        name.hasPrefix("en")
    }
}

/// How the footer writes each value: short, fixed-width-friendly, binary
/// units (a 16 GB Mac has 16 GiB).
public enum FooterFormat {
    private static let kilo = 1024.0

    /// "23%".
    public static func percent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
    }

    /// "11.2/16 GB": used with one decimal, the total whole.
    public static func memory(used: UInt64, total: UInt64) -> String {
        let gib = kilo * kilo * kilo
        let usedGB = Double(used) / gib
        let totalGB = Double(total) / gib
        return "\(oneDecimal(usedGB))/\(Int(totalGB.rounded())) GB"
    }

    /// "0 KB/s", "340 KB/s", "1.2 MB/s", "12 MB/s", "1.1 GB/s".
    public static func rate(_ bytesPerSecond: UInt64) -> String {
        let value = Double(bytesPerSecond)
        if value < kilo * kilo {
            return "\(Int((value / kilo).rounded())) KB/s"
        }
        if value < kilo * kilo * kilo {
            return "\(scaled(value / (kilo * kilo))) MB/s"
        }
        return "\(scaled(value / (kilo * kilo * kilo))) GB/s"
    }

    /// One decimal under 10, whole numbers from 10 on.
    private static func scaled(_ value: Double) -> String {
        value < 9.95 ? oneDecimal(value) : "\(Int(value.rounded()))"
    }

    private static func oneDecimal(_ value: Double) -> String {
        let tenths = Int((value * 10).rounded())
        return "\(tenths / 10).\(tenths % 10)"
    }
}
