//! The footer's system stats (CPU, memory, network): the arithmetic on two
//! samples of the system's counters, and reading Linux's `/proc` files.
//! The sampling itself (GetSystemTimes, GlobalMemoryStatusEx, GetIfTable2
//! on Windows; reading the files on Linux) lives in the app.

use std::collections::HashMap;

/// CPU time since boot, summed over every core (100 ns units on Windows,
/// clock ticks on Linux: only the ratio between samples matters).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CpuTimes {
    pub busy: u64,
    pub total: u64,
}

impl CpuTimes {
    /// From GetSystemTimes, whose kernel time includes idle time.
    pub fn from_system_times(idle: u64, kernel: u64, user: u64) -> CpuTimes {
        let total = kernel + user;
        CpuTimes { busy: total.saturating_sub(idle), total }
    }

    /// From the first (`cpu `, all cores) line of `/proc/stat`: user nice
    /// system idle iowait irq softirq steal (guest time is already in
    /// user). Idle and iowait are idle.
    pub fn from_proc_stat(text: &str) -> Option<CpuTimes> {
        let line = text.lines().find(|l| l.starts_with("cpu "))?;
        let fields: Vec<u64> = line.split_whitespace().skip(1).take(8).map(|f| f.parse().ok()).collect::<Option<_>>()?;
        if fields.len() < 4 {
            return None;
        }
        let total: u64 = fields.iter().sum();
        let idle = fields[3] + fields.get(4).copied().unwrap_or(0);
        Some(CpuTimes { busy: total.saturating_sub(idle), total })
    }
}

/// Used (total less available) and total memory in bytes, from
/// `/proc/meminfo` (whose values are in KiB).
pub fn memory_from_meminfo(text: &str) -> Option<(u64, u64)> {
    let value = |key: &str| -> Option<u64> {
        let line = text.lines().find(|l| l.starts_with(key) && l[key.len()..].starts_with(':'))?;
        line[key.len() + 1..].split_whitespace().next()?.parse::<u64>().ok().map(|kib| kib * 1024)
    };
    let total = value("MemTotal")?;
    let available = value("MemAvailable").or_else(|| Some(value("MemFree")? + value("Buffers").unwrap_or(0) + value("Cached").unwrap_or(0)))?;
    Some((total.saturating_sub(available), total))
}

/// Bytes in and out per interface from `/proc/net/dev`, keeping those
/// `counts` accepts (by name), keyed by a hash of the name.
pub fn network_from_proc_net_dev(text: &str, counts: &dyn Fn(&str) -> bool) -> HashMap<u64, NetCounters> {
    use std::hash::{Hash, Hasher};
    let mut counters = HashMap::new();
    for line in text.lines().skip(2) {
        let Some((name, rest)) = line.split_once(':') else { continue };
        let name = name.trim();
        if !counts(name) {
            continue;
        }
        let fields: Vec<u64> = rest.split_whitespace().filter_map(|f| f.parse().ok()).collect();
        if fields.len() < 9 {
            continue;
        }
        let mut hasher = std::collections::hash_map::DefaultHasher::new();
        name.hash(&mut hasher);
        counters.insert(hasher.finish(), NetCounters { received: fields[0], sent: fields[8] });
    }
    counters
}

/// The share of CPU time spent busy between two samples, 0-100; None when
/// no time passed (or the counters went backwards).
pub fn cpu_percent(old: CpuTimes, new: CpuTimes) -> Option<f64> {
    if new.total <= old.total || new.busy < old.busy {
        return None;
    }
    let percent = (new.busy - old.busy) as f64 / (new.total - old.total) as f64 * 100.0;
    Some(percent.clamp(0.0, 100.0))
}

/// Bytes an interface has received and sent since it came up.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct NetCounters {
    pub received: u64,
    pub sent: u64,
}

/// Bytes per second received and sent, over the interfaces in both
/// samples (keyed by interface; one that came or went in between is left
/// out, and a counter that went down was reset and counts as 0).
pub fn network_rate(old: &HashMap<u64, NetCounters>, new: &HashMap<u64, NetCounters>, seconds: f64) -> Option<NetCounters> {
    if seconds <= 0.0 {
        return None;
    }
    let (mut received, mut sent) = (0u64, 0u64);
    for (key, now) in new {
        let Some(before) = old.get(key) else { continue };
        received += now.received.saturating_sub(before.received);
        sent += now.sent.saturating_sub(before.sent);
    }
    Some(NetCounters {
        received: (received as f64 / seconds).round() as u64,
        sent: (sent as f64 / seconds).round() as u64,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_linux_cpu_times() {
        let text = "cpu  100 5 50 800 20 3 2 0 0 0\ncpu0 50 2 25 400 10 1 1 0 0 0\nintr 1\n";
        let times = CpuTimes::from_proc_stat(text).unwrap();
        assert_eq!(times.total, 980);
        assert_eq!(times.busy, 160);
        assert_eq!(CpuTimes::from_proc_stat("intr 1"), None);
    }

    #[test]
    fn reads_linux_memory() {
        let text = "MemTotal:       16000 kB\nMemFree:  1000 kB\nMemAvailable:   6000 kB\nBuffers: 1 kB\n";
        assert_eq!(memory_from_meminfo(text), Some((10_000 * 1024, 16_000 * 1024)));
        let old_kernel = "MemTotal: 100 kB\nMemFree: 10 kB\nBuffers: 5 kB\nCached: 25 kB\n";
        assert_eq!(memory_from_meminfo(old_kernel), Some((60 * 1024, 100 * 1024)));
        assert_eq!(memory_from_meminfo("nothing"), None);
    }

    #[test]
    fn reads_linux_network_counters() {
        let text = "Inter-|   Receive                                                |  Transmit\n \
 face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n\
    lo: 9000 10 0 0 0 0 0 0 9000 10 0 0 0 0 0 0\n\
  eth0: 1234 10 0 0 0 0 0 0 5678 10 0 0 0 0 0 0\n\
docker0: 1 1 0 0 0 0 0 0 1 1 0 0 0 0 0 0\n";
        let counters = network_from_proc_net_dev(text, &|name| name == "eth0");
        assert_eq!(counters.len(), 1);
        let only = counters.values().next().unwrap();
        assert_eq!(*only, NetCounters { received: 1234, sent: 5678 });
    }

    #[test]
    fn cpu_is_the_busy_share_between_samples() {
        let old = CpuTimes::from_system_times(800, 900, 100);
        // 100 more idle, 200 more kernel (idle included), 100 more user.
        let new = CpuTimes::from_system_times(900, 1100, 200);
        assert_eq!(cpu_percent(old, new), Some(200.0 / 300.0 * 100.0));
        assert_eq!(cpu_percent(new, new), None);
        assert_eq!(cpu_percent(new, old), None);
    }

    #[test]
    fn network_rate_sums_interfaces_in_both_samples() {
        let old = HashMap::from([(1, NetCounters { received: 1000, sent: 100 }), (2, NetCounters { received: 0, sent: 0 })]);
        let new = HashMap::from([
            (1, NetCounters { received: 5000, sent: 500 }),
            (2, NetCounters { received: 2000, sent: 300 }),
            (3, NetCounters { received: 1_000_000, sent: 1_000_000 }),
        ]);
        assert_eq!(network_rate(&old, &new, 2.0), Some(NetCounters { received: 3000, sent: 350 }));
        assert_eq!(network_rate(&old, &new, 0.0), None);
        // A reset interface counts as nothing, not a huge jump.
        let reset = HashMap::from([(1, NetCounters { received: 10, sent: 10 })]);
        assert_eq!(network_rate(&old, &reset, 1.0), Some(NetCounters { received: 0, sent: 0 }));
    }
}
