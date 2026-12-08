//! The footer's numbers: CPU, memory and network, sampled when a window's
//! footer asks (every two seconds while it shows; nothing runs otherwise),
//! plus the newer version the update check found.

use std::collections::HashMap;
use std::sync::Mutex;
use std::time::Instant;

use ghostgrid_core::stats::{self, CpuTimes, NetCounters};
use serde::Serialize;

#[derive(Debug, Clone, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FooterStatus {
    /// Percent busy since the last sample, all cores.
    pub cpu: Option<f64>,
    pub memory_used: Option<u64>,
    pub memory_total: Option<u64>,
    /// Bytes per second since the last sample, physical adapters only.
    pub net_received: Option<u64>,
    pub net_sent: Option<u64>,
    /// A newer ghostgrid the update check found.
    pub update: Option<String>,
}

struct Last {
    cpu: Option<CpuTimes>,
    net: Option<(Instant, HashMap<u64, NetCounters>)>,
}

/// One for the app: every window's footer reads the same samples, so
/// several windows asking at once share the deltas (each sees the change
/// since whichever asked last).
pub struct Sampler {
    last: Mutex<Last>,
}

impl Default for Sampler {
    fn default() -> Self {
        Sampler { last: Mutex::new(Last { cpu: None, net: None }) }
    }
}

impl Sampler {
    pub fn sample(&self, update: Option<String>) -> FooterStatus {
        let mut last = self.last.lock().unwrap();
        let mut status = FooterStatus { update, ..FooterStatus::default() };
        if let Some(now) = system::cpu_times() {
            if let Some(before) = last.cpu {
                status.cpu = stats::cpu_percent(before, now);
            }
            last.cpu = Some(now);
        }
        if let Some((used, total)) = system::memory() {
            status.memory_used = Some(used);
            status.memory_total = Some(total);
        }
        if let Some(counters) = system::network() {
            let now = Instant::now();
            if let Some((then, before)) = &last.net {
                if let Some(rate) = stats::network_rate(before, &counters, now.duration_since(*then).as_secs_f64()) {
                    status.net_received = Some(rate.received);
                    status.net_sent = Some(rate.sent);
                }
            }
            last.net = Some((now, counters));
        }
        status
    }
}

#[cfg(windows)]
mod system {
    use std::collections::HashMap;

    use ghostgrid_core::stats::{CpuTimes, NetCounters};
    use windows_sys::Win32::Foundation::{FILETIME, NO_ERROR};
    use windows_sys::Win32::NetworkManagement::IpHelper::{FreeMibTable, GetIfTable2, MIB_IF_TABLE2, MIB_IF_TYPE_LOOPBACK};
    use windows_sys::Win32::NetworkManagement::Ndis::IfOperStatusUp;
    use windows_sys::Win32::System::SystemInformation::{GlobalMemoryStatusEx, MEMORYSTATUSEX};
    use windows_sys::Win32::System::Threading::GetSystemTimes;

    fn ticks(time: FILETIME) -> u64 {
        (u64::from(time.dwHighDateTime) << 32) | u64::from(time.dwLowDateTime)
    }

    pub fn cpu_times() -> Option<CpuTimes> {
        let (mut idle, mut kernel, mut user) = (FILETIME::default(), FILETIME::default(), FILETIME::default());
        // SAFETY: three valid FILETIMEs to fill.
        if unsafe { GetSystemTimes(&mut idle, &mut kernel, &mut user) } == 0 {
            return None;
        }
        Some(CpuTimes::from_system_times(ticks(idle), ticks(kernel), ticks(user)))
    }

    /// Used (total less available) and total physical memory, in bytes.
    pub fn memory() -> Option<(u64, u64)> {
        let mut status = MEMORYSTATUSEX { dwLength: std::mem::size_of::<MEMORYSTATUSEX>() as u32, ..Default::default() };
        // SAFETY: a MEMORYSTATUSEX with dwLength set, as the call requires.
        if unsafe { GlobalMemoryStatusEx(&mut status) } == 0 {
            return None;
        }
        Some((status.ullTotalPhys.saturating_sub(status.ullAvailPhys), status.ullTotalPhys))
    }

    /// Bytes in and out of each physical adapter that is up, by interface
    /// index. Filter drivers and virtual adapters (VPNs, Hyper-V switches)
    /// repeat traffic a physical adapter already carries, so they are left
    /// out, like loopback.
    pub fn network() -> Option<HashMap<u64, NetCounters>> {
        let mut table: *mut MIB_IF_TABLE2 = std::ptr::null_mut();
        // SAFETY: GetIfTable2 allocates the table; FreeMibTable frees it.
        if unsafe { GetIfTable2(&mut table) } != NO_ERROR || table.is_null() {
            return None;
        }
        let mut counters = HashMap::new();
        // SAFETY: the table holds NumEntries rows from its Table field on.
        unsafe {
            let count = (*table).NumEntries as usize;
            let rows = std::slice::from_raw_parts((*table).Table.as_ptr(), count);
            for row in rows {
                let flags = row.InterfaceAndOperStatusFlags._bitfield;
                let hardware = flags & 0b01 != 0;
                let filter = flags & 0b10 != 0;
                if !hardware || filter || row.Type == MIB_IF_TYPE_LOOPBACK || row.OperStatus != IfOperStatusUp {
                    continue;
                }
                counters.insert(u64::from(row.InterfaceIndex), NetCounters { received: row.InOctets, sent: row.OutOctets });
            }
            FreeMibTable(table as *const _);
        }
        Some(counters)
    }
}

#[cfg(not(windows))]
mod system {
    use std::collections::HashMap;
    use std::path::Path;

    use ghostgrid_core::stats::{self, CpuTimes, NetCounters};

    pub fn cpu_times() -> Option<CpuTimes> {
        CpuTimes::from_proc_stat(&std::fs::read_to_string("/proc/stat").ok()?)
    }

    pub fn memory() -> Option<(u64, u64)> {
        stats::memory_from_meminfo(&std::fs::read_to_string("/proc/meminfo").ok()?)
    }

    /// Bytes in and out of each physical interface that is up. Virtual
    /// ones (loopback, bridges, VPN tunnels, container veths) have no
    /// `device` in sysfs and repeat traffic a physical one already carries,
    /// so they are left out, as on Windows.
    pub fn network() -> Option<HashMap<u64, NetCounters>> {
        let text = std::fs::read_to_string("/proc/net/dev").ok()?;
        let physical_and_up = |name: &str| {
            let base = Path::new("/sys/class/net").join(name);
            base.join("device").exists()
                && std::fs::read_to_string(base.join("operstate")).map(|s| s.trim() != "down").unwrap_or(true)
        };
        Some(stats::network_from_proc_net_dev(&text, &physical_and_up))
    }
}
