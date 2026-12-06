//! The footer's system stats (CPU, memory, network): the arithmetic on two
//! samples of the system's counters. The sampling itself (GetSystemTimes,
//! GlobalMemoryStatusEx, GetIfTable2) lives in the app.

use std::collections::HashMap;

/// CPU time since boot, in 100 ns units, summed over every core.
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
