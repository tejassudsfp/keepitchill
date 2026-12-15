import Foundation
import SwiftUI
import UserNotifications

// MARK: - Model

enum Severity: Int, Comparable {
    case info = 0, warning = 1, critical = 2
    static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }

    var color: Color {
        switch self {
        case .info: .blue
        case .warning: .orange
        case .critical: .red
        }
    }
}

enum InsightAction: Hashable {
    case quitApp(String)
    case showTab(Tab)
    case showApps(AppSort)
    case scanStorage
    case openURL(String)
    case openDetail(Detail)
}

struct InsightButton: Hashable {
    let label: String
    let action: InsightAction
}

struct Insight: Identifiable {
    let id: String
    let severity: Severity
    let symbol: String
    let title: String
    let detail: String
    var buttons: [InsightButton] = []
}

// MARK: - Chill score

struct ChillScore {
    var score = 100

    enum Level { case chill, warm, toasty, hot }

    var level: Level {
        switch score {
        case 85...: .chill
        case 65..<85: .warm
        case 40..<65: .toasty
        default: .hot
        }
    }

    var label: String {
        switch level {
        case .chill: "Chill"
        case .warm: "Warm"
        case .toasty: "Toasty"
        case .hot: "On fire"
        }
    }

    var symbol: String {
        switch level {
        case .chill: "snowflake"
        case .warm: "thermometer.low"
        case .toasty: "thermometer.medium"
        case .hot: "flame.fill"
        }
    }

    var color: Color {
        switch level {
        case .chill: .teal
        case .warm: .green
        case .toasty: .orange
        case .hot: .red
        }
    }

    static func compute(cpuAverage: Double, memory: MemorySnapshot, disk: DiskSnapshot, power: PowerSnapshot,
                        loadRatio: Double = 0) -> ChillScore {
        let lost = factors(cpuAverage: cpuAverage, memory: memory, disk: disk, power: power, loadRatio: loadRatio)
            .reduce(0) { $0 + $1.penalty }
        return ChillScore(score: Int(max(0, min(100, 100 - lost)).rounded()))
    }

    /// Everything the score looks at, with the points each one costs right now.
    static func factors(cpuAverage: Double, memory: MemorySnapshot, disk: DiskSnapshot, power: PowerSnapshot,
                        loadRatio: Double = 0) -> [ChillFactor] {
        var result: [ChillFactor] = []
        result.append(ChillFactor(kind: .cpu, value: "\(Fmt.percent(cpuAverage)) average",
                                  penalty: max(0, cpuAverage - 0.4) / 0.6 * 30))
        // A long run queue (many more runnable tasks than cores) is what makes the pointer and typing stutter.
        result.append(ChillFactor(kind: .queue, value: String(format: "%.1f tasks per core", loadRatio),
                                  penalty: min(15, max(0, loadRatio - 2) * 2.5)))
        let pressure: (String, Double) = switch memory.pressure {
        case .normal: ("Normal", 0)
        case .warning: ("Tight", 15)
        case .critical: ("Critical", 30)
        }
        result.append(ChillFactor(kind: .memory, value: pressure.0, penalty: pressure.1))
        result.append(ChillFactor(kind: .swap, value: memory.swapUsed > 0 ? Fmt.memory(memory.swapUsed) : "None",
                                  penalty: min(10, Double(memory.swapUsed) / 1e9 * 2)))
        var diskPenalty = 0.0
        if disk.total > 0 {
            if disk.freeFraction < 0.05 { diskPenalty = 20 } else if disk.freeFraction < 0.10 { diskPenalty = 12 } else if disk.freeFraction < 0.20 { diskPenalty = 5 }
        }
        result.append(ChillFactor(kind: .disk, value: disk.total > 0 ? "\(Fmt.percent(disk.freeFraction)) free" : "Unknown",
                                  penalty: diskPenalty))
        let heat: (String, Double) = switch power.thermal {
        case .fair: ("Warm", 5)
        case .serious: ("Hot", 20)
        case .critical: ("Throttling", 35)
        default: ("Cool", 0)
        }
        result.append(ChillFactor(kind: .heat, value: heat.0, penalty: heat.1))
        return result
    }
}

/// One input to the chill score and the points it costs.
struct ChillFactor: Identifiable {
    enum Kind { case cpu, queue, memory, swap, disk, heat }
    let kind: Kind
    let value: String
    let penalty: Double
    var id: Kind { kind }

    var title: String {
        switch kind {
        case .cpu: "CPU load"
        case .queue: "Waiting work"
        case .memory: "Memory pressure"
        case .swap: "Swap"
        case .disk: "Disk space"
        case .heat: "Heat"
        }
    }

    var symbol: String {
        switch kind {
        case .cpu: "cpu"
        case .queue: "hourglass"
        case .memory: "memorychip"
        case .swap: "arrow.left.arrow.right"
        case .disk: "internaldrive"
        case .heat: "thermometer.medium"
        }
    }

    /// How the factor reads mid-sentence ("mostly to …").
    var phrase: String {
        switch kind {
        case .cpu: "CPU load"
        case .queue: "work piling up"
        case .memory: "memory pressure"
        case .swap: "swap"
        case .disk: "low disk space"
        case .heat: "heat"
        }
    }

    /// The most a factor can cost, so the UI can show how close it is to its worst.
    var maxPenalty: Double {
        switch kind {
        case .cpu: 30
        case .queue: 15
        case .memory: 30
        case .swap: 10
        case .disk: 20
        case .heat: 35
        }
    }
}

// MARK: - Engine

/// Joins the non-nil parts with spaces. (Also keeps the type checker fast versus long `+` chains with ternaries.)
func sentence(_ parts: String?...) -> String {
    parts.compactMap { $0 }.joined(separator: " ")
}

struct InsightContext {
    let now: Date
    let cpuHistory: [Double]
    let memory: MemorySnapshot
    let disk: DiskSnapshot
    let power: PowerSnapshot
    let apps: [AppUsage]
    let upHistory: [Double]
    let report: StorageReport?
    let bootTime: Date?
    var load: Double = 0
    var cores = 1
    /// Things keeping the Mac awake, with a readable name ("caffeinate, from Warp").
    var awake: [(reason: AwakeReason, name: String)] = []
}

/// Turns raw numbers into a short list of things worth your attention. Rules use sustained
/// conditions (not single spikes) so nothing nags you about a 2-second blip.
final class InsightEngine {
    private var hotSince: [String: Date] = [:]
    private var heavyDrawSince: Date?
    private var overloadSince: Date?

    private static let systemExplanations: [String: String] = [
        "Spotlight (mds_stores)": "Spotlight is indexing files. It settles down on its own.",
        "mds": "Spotlight is indexing files. It settles down on its own.",
        "Spotlight worker": "Spotlight is indexing files. It settles down on its own.",
        "kernel_task": "macOS is deliberately holding the CPU to manage heat. Give your Mac a breather.",
        "WindowServer": "Draws everything on screen. Lots of windows, animation or external displays push it up.",
        "backupd": "Time Machine is backing up.",
        "photoanalysisd": "Photos is analysing your library. It usually runs while you're idle.",
        "mediaanalysisd": "Photos is analysing media. Usually temporary.",
        "softwareupdated": "macOS is downloading or preparing an update.",
        "bird": "iCloud Drive is syncing.",
        "cloudd": "iCloud is syncing.",
        "fileproviderd": "Cloud files are syncing.",
        "XprotectService": "macOS is scanning for malware.",
        "syspolicyd": "macOS is checking app signatures.",
        "Storage cleanup (deleted)": "macOS is freeing purgeable space. It stops on its own.",
    ]

    func evaluate(_ c: InsightContext) -> [Insight] {
        var out: [Insight] = []
        let byCPU = c.apps.sorted { $0.cpu > $1.cpu }
        let topCPUText = byCPU.prefix(2).filter { $0.cpu >= 5 }.map { "\($0.name) (\(Fmt.cpu($0.cpu)))" }.joined(separator: ", ")

        // 0. Whole machine overloaded: far more runnable work than cores, for a sustained period.
        let ratio = c.load / Double(max(c.cores, 1))
        if ratio >= 4 {
            if overloadSince == nil { overloadSince = c.now }
        } else if ratio < 3 {
            overloadSince = nil
        }
        var overloaded = false
        if let since = overloadSince, c.now.timeIntervalSince(since) >= 45, ratio >= 3 {
            overloaded = true
            let culprits = byCPU.prefix(3).filter { $0.cpu >= 15 }
            let named = culprits.map { "\($0.name) \(Fmt.cpu($0.cpu))" }.joined(separator: ", ")
            var buttons: [InsightButton] = []
            if let candidate = culprits.first(where: { $0.canQuit && !$0.isSystem }) {
                buttons.append(InsightButton(label: "Quit \(candidate.name)", action: .quitApp(candidate.id)))
            }
            buttons.append(InsightButton(label: "See apps", action: .showApps(.cpu)))
            out.append(Insight(
                id: "overload", severity: ratio >= 8 ? .critical : .warning, symbol: "gauge.with.dots.needle.100percent",
                title: "Your Mac is overloaded",
                detail: sentence("About \(Int(c.load.rounded())) tasks are queuing for \(c.cores) cores, so the pointer, typing and scrolling can stutter.",
                                 named.isEmpty ? nil : "Biggest: \(named)."),
                buttons: buttons))
        }

        // 0b. Something has kept the Mac from sleeping for a long time (leftover caffeinate, a stuck app…).
        let stuckAwake = c.awake.filter {
            !$0.reason.isExpected && $0.reason.preventsSystemSleep && c.now.timeIntervalSince($0.reason.since ?? c.now) >= 3600
        }
        if let oldest = stuckAwake.first {
            let onBattery = c.power.hasBattery && !c.power.onAC
            let age = Fmt.duration(c.now.timeIntervalSince(oldest.reason.since ?? c.now))
            out.append(Insight(
                id: "awake", severity: onBattery ? .warning : .info, symbol: "moon.zzz",
                title: stuckAwake.count == 1 ? "\(oldest.name) is keeping your Mac awake"
                                             : "\(stuckAwake.count) things are keeping your Mac awake",
                detail: sentence("The oldest, \(oldest.name), has stopped your Mac from sleeping for \(age).",
                                 onBattery ? "That drains the battery when you're away." : "Your Mac won't sleep on its own while it runs."),
                buttons: [InsightButton(label: "See what", action: .openDetail(.power))]))
        }

        // 1. Apps pinning the CPU for a sustained period.
        let hot = byCPU.filter { $0.cpu >= 80 }
        let hotIDs = Set(hot.map(\.id))
        hotSince = hotSince.filter { hotIDs.contains($0.key) }
        for app in hot where hotSince[app.id] == nil { hotSince[app.id] = c.now }
        var addedHot = false
        for app in hot.prefix(2) {
            guard let since = hotSince[app.id] else { continue }
            let seconds = c.now.timeIntervalSince(since)
            guard seconds >= 90 else { continue }
            addedHot = true
            let duration = seconds >= 120 ? "for \(Int(seconds / 60)) min" : "for over a minute"
            if let explanation = Self.systemExplanations[app.name] {
                out.append(Insight(id: "hot.\(app.id)", severity: .info, symbol: "gearshape.2",
                                   title: "\(app.name) is busy",
                                   detail: "\(Fmt.cpu(app.cpu)) CPU \(duration). \(explanation)"))
            } else {
                let processes = app.processCount > 1 ? " across \(app.processCount) processes" : ""
                out.append(Insight(
                    id: "hot.\(app.id)", severity: app.cpu >= 150 || seconds >= 300 ? .warning : .info,
                    symbol: "flame",
                    title: "\(app.name) is working hard",
                    detail: "Using \(Fmt.cpu(app.cpu)) CPU\(processes) \(duration). If you're not using it, quitting will cool things down.",
                    buttons: app.canQuit ? [InsightButton(label: "Quit \(app.name)", action: .quitApp(app.id))] : []))
            }
        }

        // 2. Whole CPU saturated.
        let recentCPU = c.cpuHistory.suffix(15)
        if !addedHot, !overloaded, recentCPU.count >= 10, recentCPU.average > 0.85 {
            out.append(Insight(id: "cpu.maxed", severity: .warning, symbol: "cpu",
                               title: "CPU is maxed out",
                               detail: sentence("Running at \(Fmt.percent(recentCPU.average)) for the last half minute.", topCPUText.isEmpty ? nil : "Top: \(topCPUText)."),
                               buttons: [InsightButton(label: "See apps", action: .showApps(.cpu))]))
        }

        // 3. Memory.
        let swap = c.memory.swapUsed
        let byMemory = c.apps.sorted { $0.memory > $1.memory }
        if c.memory.pressure != .normal {
            let critical = c.memory.pressure == .critical
            let biggest = byMemory.prefix(3).map { "\($0.name) \(Fmt.memory($0.memory))" }.joined(separator: ", ")
            var buttons: [InsightButton] = []
            if let candidate = byMemory.prefix(4).first(where: \.canQuit) {
                buttons.append(InsightButton(label: "Quit \(candidate.name)", action: .quitApp(candidate.id)))
            }
            buttons.append(InsightButton(label: "See apps", action: .showApps(.memory)))
            out.append(Insight(
                id: "memory.pressure", severity: critical ? .critical : .warning, symbol: "memorychip",
                title: critical ? "Memory is critically low" : "Memory is under pressure",
                detail: sentence(swap > 500_000_000
                                    ? "Your Mac is compressing memory and swapping \(Fmt.memory(swap)) to disk, which slows everything down."
                                    : "Your Mac is compressing memory, which slows everything down.",
                                 biggest.isEmpty ? nil : "Biggest: \(biggest)."),
                buttons: buttons))
        } else if swap > 3_000_000_000 {
            out.append(Insight(id: "memory.swap", severity: .info, symbol: "arrow.left.arrow.right",
                               title: "\(Fmt.memory(swap)) is swapped to disk",
                               detail: "Leftover from an earlier memory crunch. Restarting heavy apps (or your Mac) clears it."))
        }

        // 4. Disk space.
        if c.disk.total > 0 {
            let free = c.disk.available
            var severity: Severity?
            if c.disk.freeFraction < 0.08 || free < 15_000_000_000 { severity = .critical }
            else if c.disk.freeFraction < 0.15 || free < 30_000_000_000 { severity = .warning }
            if let severity {
                var buttons = [InsightButton(label: "Free up space", action: .showTab(.storage))]
                if c.report == nil { buttons.append(InsightButton(label: "Scan storage", action: .scanStorage)) }
                out.append(Insight(id: "disk.low", severity: severity, symbol: "internaldrive",
                                   title: severity == .critical ? "Almost out of disk space" : "Disk space is getting low",
                                   detail: "Only \(Fmt.bytes(free)) free of \(Fmt.bytes(c.disk.total)). macOS needs room for swap, updates and caches.",
                                   buttons: buttons))
            }
        }

        // 5. Easy storage wins from the last scan.
        if let report = c.report, c.now.timeIntervalSince(report.scannedAt) < 14 * 86_400 {
            let safe = report.safeReclaimableBytes
            if safe >= 1_000_000_000 {
                out.append(Insight(id: "storage.reclaimable", severity: .info, symbol: "sparkles",
                                   title: "\(Fmt.bytes(safe)) is easy to free up",
                                   detail: "Caches, logs and build leftovers that apps rebuild on their own.",
                                   buttons: [InsightButton(label: "Review", action: .showTab(.storage))]))
            }
        }

        // 6. Heat.
        switch c.power.thermal {
        case .serious, .critical:
            out.append(Insight(id: "thermal", severity: c.power.thermal == .critical ? .critical : .warning, symbol: "thermometer.high",
                               title: "Your Mac is running hot",
                               detail: sentence("macOS is slowing things down to cool off.", topCPUText.isEmpty ? nil : "Biggest load: \(topCPUText)."),
                               buttons: [InsightButton(label: "See apps", action: .showApps(.cpu))]))
        default: break
        }

        // 7. Battery.
        let p = c.power
        if p.hasBattery, !p.onAC {
            let drains = c.apps.filter { $0.hasEnergy && $0.energyW >= 0.3 }.sorted { $0.energyW > $1.energyW }.prefix(3)
            let drainText = drains.map { "\($0.name) (\(Fmt.watts($0.energyW)))" }.joined(separator: ", ")
            if p.percent <= 20 {
                var buttons: [InsightButton] = []
                if let top = drains.first(where: \.canQuit) { buttons.append(InsightButton(label: "Quit \(top.name)", action: .quitApp(top.id))) }
                if !p.lowPowerMode {
                    buttons.append(InsightButton(label: "Low Power Mode…", action: .openURL("x-apple.systempreferences:com.apple.Battery-Settings.extension")))
                }
                out.append(Insight(
                    id: "battery.low", severity: p.percent <= 10 ? .critical : .warning, symbol: "battery.25percent",
                    title: "Battery at \(p.percent)%",
                    detail: sentence(p.minutesRemaining.map { "About \(Fmt.minutes($0)) left." },
                                    drainText.isEmpty ? nil : "Biggest drains: \(drainText).",
                                    p.lowPowerMode ? nil : "Low Power Mode would stretch it."),
                    buttons: buttons))
            }
            if let watts = p.systemWatts, watts >= 20 {
                heavyDrawSince = heavyDrawSince ?? c.now
                if c.now.timeIntervalSince(heavyDrawSince!) >= 60 {
                    out.append(Insight(id: "battery.drain", severity: .warning, symbol: "bolt.batteryblock",
                                       title: "Draining battery fast",
                                       detail: sentence("Your Mac is drawing \(Fmt.watts(watts)) on battery.", drainText.isEmpty ? nil : "Biggest drains: \(drainText)."),
                                       buttons: [InsightButton(label: "See energy use", action: .showApps(.energy))]))
                }
            } else {
                heavyDrawSince = nil
            }
        } else {
            heavyDrawSince = nil
        }
        if let health = p.health, health < 0.8 {
            out.append(Insight(id: "battery.health", severity: .info, symbol: "battery.100percent.circle",
                               title: "Battery health is \(Fmt.percent(health))",
                               detail: "It holds noticeably less charge than when new. System Settings › Battery has service info.",
                               buttons: [InsightButton(label: "Battery Settings", action: .openURL("x-apple.systempreferences:com.apple.Battery-Settings.extension"))]))
        }

        // 8. Long uptime.
        if let boot = c.bootTime {
            let days = c.now.timeIntervalSince(boot) / 86_400
            if days >= 14 || (days >= 5 && swap > 2_000_000_000) {
                out.append(Insight(id: "uptime", severity: .info, symbol: "arrow.clockwise",
                                   title: "Time for a restart",
                                   detail: "Up for \(Int(days)) days. A restart clears swap and leaked memory and installs pending updates."))
            }
        }

        // 9. Sustained heavy upload.
        let recentUp = c.upHistory.suffix(20)
        if recentUp.count >= 15, recentUp.average > 2_000_000 {
            out.append(Insight(id: "network.upload", severity: .info, symbol: "arrow.up.circle",
                               title: "Heavy upload in progress",
                               detail: "Something is sending about \(Fmt.rate(recentUp.average)). Open Apps › Network to see what.",
                               buttons: [InsightButton(label: "See network", action: .showApps(.network))]))
        }

        return out.enumerated().sorted {
            $0.element.severity != $1.element.severity ? $0.element.severity > $1.element.severity : $0.offset < $1.offset
        }.map(\.element)
    }
}

// MARK: - Notifications

@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private var lastSent: [String: Date] = [:]
    private var previousIDs: Set<String> = []

    /// UNUserNotificationCenter crashes outside a real .app bundle (e.g. `swift run`).
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleURL.pathExtension == "app" ? UNUserNotificationCenter.current() : nil
    }

    func setUp() { center?.delegate = self }

    func requestAuthorization() {
        center?.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Notifies once when a warning appears, then stays quiet about it for an hour.
    func process(_ insights: [Insight], enabled: Bool) {
        let current = insights.filter { $0.severity >= .warning }
        let ids = Set(current.map(\.id))
        defer { previousIDs = ids }
        guard enabled, let center else { return }
        for insight in current where !previousIDs.contains(insight.id) {
            if let last = lastSent[insight.id], Date().timeIntervalSince(last) < 3600 { continue }
            lastSent[insight.id] = Date()
            let content = UNMutableNotificationContent()
            content.title = insight.title
            content.body = insight.detail
            center.add(UNNotificationRequest(identifier: "\(insight.id).\(UUID().uuidString)", content: content, trigger: nil))
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
