import AppKit
import Darwin
import GhostGridCore
import Sparkle
import SwiftUI

/// The footer along the bottom of each window: the running version, a new
/// version when there is one, the model the LLM integration uses
/// (optional), then CPU, memory, network and the time. Settings > Footer
/// turns it off.
struct StatusFooterView: View {
    @ObservedObject private var status = FooterStatus.shared
    @ObservedObject private var settings = GhostGridSettings.shared

    static let height: CGFloat = 22

    /// The running version, from Info.plist (nil in a bare `swift run`).
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    var body: some View {
        HStack(spacing: 14) {
            if let version = Self.version {
                Text("v\(version)")
                    .help("ghostgrid \(version)")
            }
            if let version = status.update {
                Button {
                    NSApp.sendAction(#selector(AppDelegate.checkForUpdates(_:)), to: nil, from: nil)
                } label: {
                    Label("ghostgrid \(version) available", systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(settings.accent.color)
                .help("Install ghostgrid \(version). Your shells keep running through the update.")
            }
            if settings.llmEnabled, settings.footerShowsModel {
                model
            }
            Spacer(minLength: 8)
            item("cpu", status.cpu.map(FooterFormat.percent) ?? "-", help: "CPU, all cores")
            item("memorychip", status.memoryUsed.map { FooterFormat.memory(used: $0, total: status.memoryTotal) } ?? "-",
                 help: "Memory used (app memory, wired and compressed), of the Mac's total")
            item("arrow.up.arrow.down", network, help: "Network: received and sent per second, Wi-Fi and Ethernet")
            Text(status.now, format: .dateTime.hour().minute())
                .help(status.now.formatted(date: .complete, time: .shortened))
        }
        .font(.system(size: 11).monospacedDigit())
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(height: Self.height)
    }

    private var network: String {
        guard let rate = status.network else { return "-" }
        return "\u{2193}\(FooterFormat.rate(rate.received)) \u{2191}\(FooterFormat.rate(rate.sent))"
    }

    @ViewBuilder private var model: some View {
        switch status.model {
        case let .ready(name):
            item("sparkles", name, help: "The model LLM integration asks (Settings > LLM integration)")
        case .unavailable:
            item("sparkles", "no model", help: "No model is loaded at \(settings.modelEndpoint)")
                .opacity(0.6)
        case .unknown:
            EmptyView()
        }
    }

    private func item(_ symbol: String, _ text: String, help: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
            Text(text)
        }
        .help(help)
    }
}

/// What every window's footer shows, sampled once for all of them every
/// two seconds while any footer is showing (a few system calls; nothing
/// runs while footers are off). The model is looked up once a minute.
@MainActor
final class FooterStatus: ObservableObject {
    static let shared = FooterStatus()

    enum Model: Equatable {
        case unknown
        case ready(String)
        case unavailable
    }

    @Published private(set) var cpu: Double?
    @Published private(set) var memoryUsed: UInt64?
    let memoryTotal = ProcessInfo.processInfo.physicalMemory
    @Published private(set) var network: NetworkCounters?
    @Published private(set) var now = Date()
    /// A newer version from the appcast (UpdateWatcher), nil when up to date.
    @Published var update: String?
    @Published private(set) var model = Model.unknown

    private var viewers = 0
    private var sampling: Task<Void, Never>?
    private var lookingUpModel: Task<Void, Never>?
    private var lastTicks: CPUTicks?
    private var lastCounters: [String: NetworkCounters]?
    private var lastSample: Date?

    private init() {
        NotificationCenter.default.addObserver(
            forName: GhostGridSettings.didChange, object: nil, queue: .main,
        ) { _ in
            MainActor.assumeIsolated { FooterStatus.shared.refreshModel() }
        }
    }

    /// A footer came into view (`true`) or went (`false`).
    func footer(showing: Bool) {
        viewers = max(0, viewers + (showing ? 1 : -1))
        if viewers > 0, sampling == nil {
            sampling = Task { @MainActor [weak self] in
                var tick = 0
                while !Task.isCancelled {
                    guard let self else { return }
                    sample()
                    if tick % 30 == 0 { refreshModel() }
                    tick += 1
                    try? await Task.sleep(for: .seconds(2))
                }
            }
        } else if viewers == 0 {
            sampling?.cancel()
            sampling = nil
            lastTicks = nil
            lastCounters = nil
        }
    }

    private func sample() {
        let time = Date()
        now = time
        if let ticks = SystemSampler.cpuTicks() {
            if let lastTicks, let percent = SystemStats.cpuPercent(from: lastTicks, to: ticks) { cpu = percent }
            lastTicks = ticks
        }
        memoryUsed = SystemSampler.memoryUsed()
        let counters = SystemSampler.networkCounters()
        if let lastCounters, let lastSample {
            network = SystemStats.networkRate(from: lastCounters, to: counters, seconds: time.timeIntervalSince(lastSample))
        }
        lastCounters = counters
        lastSample = time
    }

    /// The model Settings names, or the one the server has loaded; only
    /// while LLM integration and its footer toggle are on.
    func refreshModel() {
        let settings = GhostGridSettings.shared
        guard settings.llmEnabled, settings.footerShowsModel, viewers > 0 else {
            lookingUpModel?.cancel()
            lookingUpModel = nil
            model = .unknown
            return
        }
        let configured = settings.modelName.trimmingCharacters(in: .whitespaces)
        if !configured.isEmpty {
            model = .ready(configured)
            return
        }
        guard lookingUpModel == nil else { return }
        let endpoint = settings.modelEndpoint.trimmingCharacters(in: .whitespaces)
        lookingUpModel = Task { @MainActor [weak self] in
            let found = try? await LocalModel.firstModel(endpoint: endpoint)
            guard let self, !Task.isCancelled else { return }
            model = found.map(Model.ready) ?? .unavailable
            lookingUpModel = nil
        }
    }
}

/// Tells the footer when the appcast has a newer version: Sparkle's own
/// daily check, Check for Updates, and AppDelegate's quiet probe
/// (checkForUpdateInformation, which shows nothing) all report here.
final class UpdateWatcher: NSObject, SPUUpdaterDelegate {
    func updater(_: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let version = item.displayVersionString
        Task { @MainActor in FooterStatus.shared.update = version }
    }

    func updaterDidNotFindUpdate(_: SPUUpdater) {
        Task { @MainActor in FooterStatus.shared.update = nil }
    }
}

/// The system's counters, read with Mach host statistics and getifaddrs.
enum SystemSampler {
    private static let host = mach_host_self()

    /// CPU ticks since boot, all cores.
    static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = info.cpu_ticks
        return CPUTicks(user: UInt64(ticks.0), system: UInt64(ticks.1), idle: UInt64(ticks.2), nice: UInt64(ticks.3))
    }

    /// Memory used as Activity Monitor counts it: app memory (anonymous
    /// pages that cannot be purged), wired and compressed.
    static func memoryUsed() -> UInt64? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        var pageSize: vm_size_t = 0
        guard host_page_size(host, &pageSize) == KERN_SUCCESS else { return nil }
        let anonymous = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        let app = anonymous > purgeable ? anonymous - purgeable : 0
        let pages = app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        return pages * UInt64(pageSize)
    }

    /// Bytes in and out of each counted interface (SystemStats.countsInterface)
    /// that is up.
    static func networkCounters() -> [String: NetworkCounters] {
        var counters: [String: NetworkCounters] = [:]
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return counters }
        defer { freeifaddrs(head) }
        var cursor = head
        while let entry = cursor {
            cursor = entry.pointee.ifa_next
            let interface = entry.pointee
            guard let address = interface.ifa_addr, address.pointee.sa_family == sa_family_t(AF_LINK),
                  interface.ifa_flags & UInt32(IFF_UP) != 0,
                  let data = interface.ifa_data
            else { continue }
            let name = String(cString: interface.ifa_name)
            guard SystemStats.countsInterface(name) else { continue }
            let link = data.assumingMemoryBound(to: if_data.self).pointee
            counters[name] = NetworkCounters(received: UInt64(link.ifi_ibytes), sent: UInt64(link.ifi_obytes))
        }
        return counters
    }
}
