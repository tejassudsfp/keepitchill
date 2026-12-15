import AppKit
import Observation
import ServiceManagement
import SwiftUI

enum Tab: String, CaseIterable, Identifiable, Hashable {
    case overview = "Overview", apps = "Apps", storage = "Storage", settings = "Settings"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .overview: "gauge.with.dots.needle.67percent"
        case .apps: "square.stack.3d.up.fill"
        case .storage: "internaldrive.fill"
        case .settings: "gearshape.fill"
        }
    }
}

/// A drill-down page, opened by tapping a tile or a row.
enum Detail: Hashable {
    case score, cpu, memory, disk, network, power
    case app(String)
}

enum AppSort: String, CaseIterable, Identifiable, Hashable {
    case cpu = "CPU", memory = "Memory", gpu = "GPU", energy = "Energy", network = "Network"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .gpu: "square.3.layers.3d"
        case .energy: "bolt.fill"
        case .network: "arrow.up.arrow.down"
        }
    }
}

enum MenuBarMode: String, CaseIterable, Identifiable {
    case icon, cpu, cpuMemory, score
    var id: String { rawValue }
    var label: String {
        switch self {
        case .icon: "Icon"
        case .cpu: "CPU"
        case .cpuMemory: "CPU + RAM"
        case .score: "Score"
        }
    }
}

enum AutoScan: String, CaseIterable, Identifiable {
    case off, every6h, daily, weekly
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: "Off"
        case .every6h: "6 hours"
        case .daily: "Daily"
        case .weekly: "Weekly"
        }
    }
    var interval: TimeInterval? {
        switch self {
        case .off: nil
        case .every6h: 6 * 3600
        case .daily: 86_400
        case .weekly: 7 * 86_400
        }
    }
}

@MainActor
@Observable
final class Settings {
    @ObservationIgnored private let defaults = UserDefaults.standard

    var menuBarMode: MenuBarMode { didSet { defaults.set(menuBarMode.rawValue, forKey: "menuBarMode") } }
    var refreshInterval: Double { didSet { defaults.set(refreshInterval, forKey: "refreshInterval") } }
    var notificationsEnabled: Bool { didSet { defaults.set(notificationsEnabled, forKey: "notifications") } }
    var autoScan: AutoScan { didSet { defaults.set(autoScan.rawValue, forKey: "autoScan") } }
    var bigFileThresholdMB: Int { didSet { defaults.set(bigFileThresholdMB, forKey: "bigFileThresholdMB") } }

    init() {
        menuBarMode = MenuBarMode(rawValue: defaults.string(forKey: "menuBarMode") ?? "") ?? .cpu
        let interval = defaults.double(forKey: "refreshInterval")
        refreshInterval = interval > 0 ? interval : 2
        notificationsEnabled = defaults.object(forKey: "notifications") as? Bool ?? true
        autoScan = AutoScan(rawValue: defaults.string(forKey: "autoScan") ?? "") ?? .daily
        let threshold = defaults.integer(forKey: "bigFileThresholdMB")
        bigFileThresholdMB = threshold > 0 ? threshold : 250
    }
}

struct Toast: Identifiable {
    let id = UUID()
    var symbol = "checkmark.circle.fill"
    let message: String
    var actionLabel: String?
    var action: (() -> Void)?
}

struct Confirmation: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let confirmLabel: String
    var destructive = true
    let onConfirm: () -> Void
}

@MainActor
@Observable
final class AppStore {
    static let shared = AppStore()

    let settings = Settings()
    var machine = MachineInfo.current
    var bootTime = Sysctl.bootTime

    // Live metrics
    var cpu = CPUSnapshot()
    var memory = MemorySnapshot()
    var disk = DiskSnapshot()
    var network = NetworkSnapshot()
    var power = PowerSnapshot()
    var gpu: Double?
    var apps: [AppUsage] = []
    var processes: [ProcessUsage] = []
    var appNetwork: [String: NetRate] = [:]
    /// Share of the GPU each app used recently (1 = the whole GPU). Measured only while the window is open.
    var appGPU: [String: Double] = [:]
    var gpuMeasured = false
    var networkMeasured = false
    var selfCPU = 0.0
    var selfMemory: UInt64 = 0

    var cpuHistory: [Double] = []
    var downHistory: [Double] = []
    var upHistory: [Double] = []
    var memoryHistory: [Double] = []
    var diskReadHistory: [Double] = []
    var diskWriteHistory: [Double] = []
    var loadHistory: [Double] = []
    var gpuHistory: [Double] = []
    var coreCount = max(ProcessInfo.processInfo.activeProcessorCount, 1)
    /// Set by demo mode: keeps sample data on screen instead of live sampling.
    @ObservationIgnored var frozen = false

    var insights: [Insight] = []
    var chill = ChillScore()
    var chillFactors: [ChillFactor] = []
    private var snoozedUntil: [String: Date] = [:]

    // UI state
    var tab: Tab = .overview { didSet { path = [] } }
    /// Drill-down pages on top of the current tab; the last one is showing.
    var path: [Detail] = []
    var detail: Detail? { path.last }
    var appSort: AppSort = .cpu
    private(set) var isVisible = false
    var toast: Toast?
    var confirmation: Confirmation?
    var launchAtLogin = SMAppService.mainApp.status == .enabled

    // Storage
    var report: StorageReport?
    var scanProgress: ScanProgress?
    var isScanning: Bool { scanProgress != nil }

    @ObservationIgnored private let sampler = MetricsSampler()
    @ObservationIgnored private let netTop = NetTopSampler()
    @ObservationIgnored private let engine = InsightEngine()
    @ObservationIgnored private let notifier = Notifier()
    @ObservationIgnored private var loopTask: Task<Void, Never>?
    @ObservationIgnored private var netTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var scanner: StorageScanner?
    @ObservationIgnored private var pidToApp: [Int32: String] = [:]
    @ObservationIgnored private var lastProcessSample = Date.distantPast
    @ObservationIgnored private var lastPowerSample = Date.distantPast
    @ObservationIgnored private var lastAutoScanCheck = Date()
    @ObservationIgnored private var started = false
    @ObservationIgnored private var ticks = 0

    private init() {
        report = StorageReport.load()
    }

    func start() {
        guard !started else { return }
        started = true
        notifier.setUp()
        if settings.notificationsEnabled { notifier.requestAuthorization() }
        restartLoop()
    }

    // MARK: Sampling loop

    private func restartLoop() {
        loopTask?.cancel()
        loopTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.tick()
                // Slow down when nobody is looking; the tolerance lets macOS batch wake-ups to save energy.
                let interval = self.isVisible ? self.settings.refreshInterval : max(self.settings.refreshInterval, 3)
                do { try await Task.sleep(for: .seconds(interval), tolerance: .seconds(interval * 0.25)) } catch { return }
            }
        }
    }

    private func tick() async {
        let now = Date()
        let wantProcesses = now.timeIntervalSince(lastProcessSample) >= (isVisible ? 1.5 : 10)
        let wantPower = now.timeIntervalSince(lastPowerSample) >= (isVisible ? 5 : 20)
        if wantProcesses { lastProcessSample = now }
        if wantPower { lastPowerSample = now }

        let result = await sampler.sample(includeProcesses: wantProcesses, includePower: wantPower,
                                          includeGPUClients: isVisible)
        cpu = result.cpu
        memory = result.memory
        disk = result.disk
        network = result.network
        gpu = result.gpu
        if let power = result.power { self.power = power }
        if let processes = result.processes {
            apps = processes.apps
            self.processes = processes.processes
            pidToApp = processes.pidToApp
            selfCPU = processes.selfCPU
            selfMemory = processes.selfMemory
        }
        if let clients = result.gpuClients { applyGPU(clients) }
        ticks += 1
        // The very first reading has no previous sample to diff against (CPU, network and disk read 0), so skip it.
        guard ticks > 1 else { refreshInsights(); return }
        Self.push(&cpuHistory, result.cpu.total)
        Self.push(&downHistory, result.network.downRate)
        Self.push(&upHistory, result.network.upRate)
        Self.push(&memoryHistory, result.memory.usedFraction)
        Self.push(&diskReadHistory, result.disk.readRate)
        Self.push(&diskWriteHistory, result.disk.writeRate)
        Self.push(&loadHistory, result.cpu.load1)
        Self.push(&gpuHistory, result.gpu ?? 0)

        refreshInsights()
        maybeAutoScan(now)
    }

    private static func push(_ values: inout [Double], _ value: Double, capacity: Int = 60) {
        values.append(value)
        if values.count > capacity { values.removeFirst(values.count - capacity) }
    }

    func setVisible(_ visible: Bool) {
        guard !frozen, visible != isVisible else { return }
        isVisible = visible
        if visible {
            restartLoop()          // refresh immediately on open
            startNetworkLoop()
        } else {
            path = []              // reopen on the tab, not deep inside a page
        }
    }

    private func startNetworkLoop() {
        guard netTask == nil else { return }
        let sampler = netTop
        netTask = Task { [weak self] in
            while !Task.isCancelled {
                let rates = await withCheckedContinuation { (continuation: CheckedContinuation<[Int32: NetRate]?, Never>) in
                    DispatchQueue.global(qos: .utility).async { continuation.resume(returning: sampler.sample()) }
                }
                guard let self else { return }
                if let rates { self.applyNetwork(rates) }
                if !self.isVisible { break }
            }
            self?.netTask = nil
        }
    }

    private func applyNetwork(_ rates: [Int32: NetRate]) {
        var byApp: [String: NetRate] = [:]
        for (pid, rate) in rates {
            guard let id = pidToApp[pid] else { continue }
            byApp[id, default: NetRate()].down += rate.down
            byApp[id, default: NetRate()].up += rate.up
        }
        appNetwork = byApp
        networkMeasured = true
    }

    private func applyGPU(_ shares: [Int32: Double]) {
        var byApp: [String: Double] = [:]
        for (pid, share) in shares {
            guard let id = pidToApp[pid] else { continue }
            byApp[id, default: 0] += share
        }
        appGPU = byApp
        gpuMeasured = true
    }

    // MARK: Navigation

    func open(_ detail: Detail) {
        if path.last != detail { path.append(detail) }
    }

    func back() {
        _ = path.popLast()
    }

    // MARK: Insights

    private func refreshInsights() {
        insights = engine.evaluate(InsightContext(
            now: Date(), cpuHistory: cpuHistory, memory: memory, disk: disk, power: power,
            apps: apps, upHistory: upHistory, report: report, bootTime: bootTime,
            load: cpu.load1, cores: coreCount))
        chillFactors = ChillScore.factors(cpuAverage: cpuHistory.suffix(10).average, memory: memory, disk: disk, power: power,
                                          loadRatio: cpu.load1 / Double(coreCount))
        chill = ChillScore.compute(cpuAverage: cpuHistory.suffix(10).average, memory: memory, disk: disk, power: power,
                                   loadRatio: cpu.load1 / Double(coreCount))
        notifier.process(visibleInsights, enabled: settings.notificationsEnabled)
    }

    var visibleInsights: [Insight] {
        let now = Date()
        return insights.filter { (snoozedUntil[$0.id] ?? .distantPast) < now }
    }

    func snooze(_ insight: Insight) {
        snoozedUntil[insight.id] = Date().addingTimeInterval(6 * 3600)
        showToast("Hidden for 6 hours", symbol: "moon.zzz.fill")
    }

    // MARK: Apps

    var sortedApps: [AppUsage] {
        switch appSort {
        case .cpu: apps.sorted { $0.cpu > $1.cpu }
        case .memory: apps.sorted { $0.memory > $1.memory }
        case .gpu: apps.filter { (appGPU[$0.id] ?? 0) >= 0.001 }
            .sorted { (appGPU[$0.id] ?? 0) > (appGPU[$1.id] ?? 0) }
        case .energy: apps.filter(\.hasEnergy).sorted { $0.energyW > $1.energyW }
        case .network: apps.filter { (appNetwork[$0.id]?.total ?? 0) > 0 }
            .sorted { (appNetwork[$0.id]?.total ?? 0) > (appNetwork[$1.id]?.total ?? 0) }
        }
    }

    func perform(_ action: InsightAction) {
        switch action {
        case .quitApp(let id): confirmQuit(id)
        case .showTab(let tab): self.tab = tab
        case .showApps(let sort): appSort = sort; tab = .apps
        case .scanStorage: tab = .storage; startScan(manual: true)
        case .openURL(let string): if let url = URL(string: string) { NSWorkspace.shared.open(url) }
        }
    }

    func confirmQuit(_ id: String, force: Bool = false) {
        guard let app = apps.first(where: { $0.id == id }) else { return }
        confirmation = Confirmation(
            title: force ? "Force quit \(app.name)?" : "Quit \(app.name)?",
            message: force ? "Any unsaved changes in \(app.name) will be lost."
                : "\(app.name) closes normally and can ask you to save first.",
            confirmLabel: force ? "Force Quit" : "Quit",
            destructive: force
        ) { [weak self] in self?.quit(app, force: force) }
    }

    private func quit(_ app: AppUsage, force: Bool) {
        var handled = false
        if let path = app.appPath {
            for running in NSWorkspace.shared.runningApplications where running.bundleURL?.path == path {
                handled = true
                _ = force ? running.forceTerminate() : running.terminate()
            }
        }
        if !handled || force {
            for pid in app.ownPids { kill(pid, force ? SIGKILL : SIGTERM) }
        }
        showToast(force ? "Force quit \(app.name)" : "Asked \(app.name) to quit", symbol: "xmark.circle.fill")
    }

    // MARK: Files

    func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func confirmTrash(_ item: BigItem) {
        confirmation = Confirmation(
            title: "Move “\(item.name)” to the Trash?",
            message: "Frees \(Fmt.bytes(item.size)) once you empty the Trash. Until then you can put it back.",
            confirmLabel: "Move to Trash"
        ) { [weak self] in
            self?.moveToTrash([URL(fileURLWithPath: item.path)]) { moved, _ in
                guard let self, moved > 0 else {
                    self?.showToast("Couldn't move \(item.name) to the Trash", symbol: "exclamationmark.triangle.fill")
                    return
                }
                self.report?.bigFiles.removeAll { $0.path == item.path }
                self.report?.save()
                self.showTrashedToast("Moved \(Fmt.bytes(item.size)) to the Trash")
            }
        }
    }

    func handle(_ item: Reclaimable) {
        guard item.action != .reveal else {
            reveal(item.paths.first ?? NSHomeDirectory())
            return
        }
        let what = item.action == .trashItems ? "\(item.paths.count) file\(item.paths.count == 1 ? "" : "s")" : "about \(Fmt.bytes(item.size))"
        confirmation = Confirmation(
            title: "Clean up \(item.title.lowercased())?",
            message: sentence("Moves \(what) to the Trash.",
                              item.safe ? "Apps recreate these files when they need them." : "Make sure you don't need them anymore."),
            confirmLabel: "Move to Trash"
        ) { [weak self] in self?.clean(item) }
    }

    private func clean(_ item: Reclaimable) {
        let urls: [URL] = item.action == .trashContents
            ? item.paths.flatMap { Self.cleanableChildren(of: $0) }
            : item.paths.map { URL(fileURLWithPath: $0) }
        moveToTrash(urls) { [weak self] moved, failed in
            guard let self else { return }
            self.report?.reclaimables.removeAll { $0.id == item.id }
            self.report?.save()
            self.refreshInsights()
            if failed == 0 {
                self.showTrashedToast("Moved \(Fmt.bytes(item.size)) to the Trash")
            } else {
                self.showTrashedToast("Moved \(moved) items to the Trash; \(failed) were in use or protected")
            }
        }
    }

    /// Children of a cache-like folder, minus macOS's own caches and ours.
    nonisolated static func cleanableChildren(of path: String) -> [URL] {
        let children = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil)) ?? []
        let ownID = Bundle.main.bundleIdentifier ?? "KeepItChill"
        return children.filter {
            let name = $0.lastPathComponent
            return !name.hasPrefix("com.apple.") && name != ownID && name != ".DS_Store"
        }
    }

    /// Always the Trash, never a permanent delete, so every cleanup can be undone.
    private func moveToTrash(_ urls: [URL], completion: @escaping @MainActor (Int, Int) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var moved = 0
            var failed: [URL] = []
            for url in urls {
                do { try FileManager.default.trashItem(at: url, resultingItemURL: nil); moved += 1 } catch { failed.append(url) }
            }
            let movedCount = moved, failedURLs = failed
            Task { @MainActor in
                // Root-owned items (e.g. App Store apps) go through Finder, which can ask for your password.
                if !failedURLs.isEmpty, failedURLs.count <= 5 {
                    NSWorkspace.shared.recycle(failedURLs) { trashed, _ in
                        let recycled = trashed.count
                        Task { @MainActor in completion(movedCount + recycled, failedURLs.count - recycled) }
                    }
                } else {
                    completion(movedCount, failedURLs.count)
                }
                await AppStore.shared.sampler.invalidateDiskCache()
            }
        }
    }

    private func showTrashedToast(_ message: String) {
        showToast(message, symbol: "trash.fill", action: ("Empty Trash", { [weak self] in self?.confirmEmptyTrash() }))
    }

    func confirmEmptyTrash() {
        confirmation = Confirmation(
            title: "Empty the Trash?",
            message: "Everything in the Trash is deleted for good. This can't be undone.",
            confirmLabel: "Empty Trash"
        ) {
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Shell.run("/usr/bin/osascript", ["-e", "tell application \"Finder\" to empty trash"])
                Task { @MainActor in
                    let store = AppStore.shared
                    if result?.status == 0 {
                        store.showToast("Trash emptied", symbol: "sparkles")
                    } else {
                        store.showToast("Couldn't empty the Trash. Allow Keep It Chill to control Finder in Privacy & Security › Automation.",
                                        symbol: "exclamationmark.triangle.fill")
                    }
                    await store.sampler.invalidateDiskCache()
                }
            }
        }
    }

    // MARK: Storage scan

    func startScan(manual: Bool) {
        guard scanner == nil else { return }
        let scanner = StorageScanner(thresholdBytes: Int64(settings.bigFileThresholdMB) * 1_000_000)
        self.scanner = scanner
        scanProgress = ScanProgress()
        // Manual scans run at utility priority; automatic ones at background priority (efficiency cores, throttled I/O).
        DispatchQueue.global(qos: manual ? .utility : .background).async {
            let report = scanner.run { progress in
                Task { @MainActor in
                    let store = AppStore.shared
                    if store.scanner === scanner { store.scanProgress = progress }
                }
            }
            Task { @MainActor in AppStore.shared.finishScan(report, from: scanner) }
        }
    }

    func cancelScan() { scanner?.cancel() }

    private func finishScan(_ report: StorageReport?, from finished: StorageScanner) {
        guard scanner === finished else { return }
        scanner = nil
        scanProgress = nil
        if let report {
            self.report = report
            report.save()
            refreshInsights()
        }
    }

    private func maybeAutoScan(_ now: Date) {
        guard now.timeIntervalSince(lastAutoScanCheck) > 300 else { return }
        lastAutoScanCheck = now
        // The first scan is always yours to start; after that it stays fresh on its own,
        // but only when the Mac is idle, cool and not low on battery.
        guard scanner == nil, let interval = settings.autoScan.interval, let report,
              now.timeIntervalSince(report.scannedAt) >= interval else { return }
        if power.hasBattery, !power.onAC, power.percent < 40 { return }
        if power.thermal == .serious || power.thermal == .critical { return }
        if cpuHistory.suffix(10).average > 0.5 { return }
        startScan(manual: false)
    }

    // MARK: Misc

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            showToast("Couldn't change the login item: \(error.localizedDescription)", symbol: "exclamationmark.triangle.fill")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setNotifications(_ enabled: Bool) {
        settings.notificationsEnabled = enabled
        if enabled { notifier.requestAuthorization() }
    }

    func showToast(_ message: String, symbol: String = "checkmark.circle.fill", action: (String, () -> Void)? = nil) {
        toast = Toast(symbol: symbol, message: message, actionLabel: action?.0, action: action?.1)
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { self?.toast = nil }
        }
    }
}
