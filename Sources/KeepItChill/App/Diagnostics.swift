import AppKit
import Foundation
import SwiftUI

/// `KeepItChill --report` prints a one-off health check to the terminal and exits.
/// Add `--scan` to include a storage scan. Handy for scripting, and for checking the numbers.
enum Diagnostics {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard args.contains("--report") else { return }

        let cpuSampler = CPUSampler(), memorySampler = MemorySampler(), diskSampler = DiskSampler()
        let networkSampler = NetworkSampler(), processSampler = ProcessSampler()
        _ = cpuSampler.sample(); _ = diskSampler.sample(); _ = networkSampler.sample(); _ = processSampler.sample()
        Thread.sleep(forTimeInterval: 2)

        let cpu = cpuSampler.sample()
        let memory = memorySampler.sample()
        let disk = diskSampler.sample()
        let network = networkSampler.sample()
        let power = PowerSampler().sample()
        let apps = processSampler.sample()?.apps ?? []
        let machine = MachineInfo.current

        print("Keep It Chill report: \(machine.chip), \(Fmt.memory(machine.memory)), \(machine.osVersion)\n")
        let gpu: String = GPUSampler.utilization().map { ", GPU \(Fmt.percent($0))" } ?? ""
        print("CPU      \(Fmt.percent(cpu.total)) (user \(Fmt.percent(cpu.user)), system \(Fmt.percent(cpu.system))), load \(String(format: "%.2f", cpu.load1))\(gpu)")
        print("Memory   \(Fmt.memory(memory.used)) of \(Fmt.memory(memory.total)) used (app \(Fmt.memory(memory.app)), wired \(Fmt.memory(memory.wired)), compressed \(Fmt.memory(memory.compressed))), swap \(Fmt.memory(memory.swapUsed)), pressure \(memory.pressure)")
        print("Disk     \(Fmt.bytes(disk.available)) free of \(Fmt.bytes(disk.total)), read \(Fmt.rate(disk.readRate)), write \(Fmt.rate(disk.writeRate))")
        print("Network  ↓ \(Fmt.rate(network.downRate))  ↑ \(Fmt.rate(network.upRate))")
        if power.hasBattery {
            let remaining = power.minutesRemaining.map { ", \(Fmt.minutes($0)) remaining" } ?? ""
            let draw = power.systemWatts.map { ", drawing \(Fmt.watts($0))" } ?? ""
            let health = power.health.map { ", health \(Fmt.percent($0))" } ?? ""
            print("Battery  \(power.percent)%\(power.isCharging ? " charging" : power.onAC ? " on AC" : " on battery")\(remaining)\(draw)\(health), \(power.cycleCount ?? 0) cycles")
        }
        print("Thermal  \(power.thermal.label)\n")

        let topCPU: [String] = apps.sorted { $0.cpu > $1.cpu }.prefix(5).map { "\($0.name) \(Fmt.cpu($0.cpu))" }
        let topMemory: [String] = apps.sorted { $0.memory > $1.memory }.prefix(5).map { "\($0.name) \(Fmt.memory($0.memory))" }
        let topEnergy: [String] = apps.filter(\.hasEnergy).sorted { $0.energyW > $1.energyW }.prefix(5).map { "\($0.name) \(Fmt.watts($0.energyW))" }
        print("Top CPU:    \(topCPU.joined(separator: ", "))")
        print("Top memory: \(topMemory.joined(separator: ", "))")
        print("Top energy: \(topEnergy.joined(separator: ", "))")
        let launched = apps.filter { $0.launchedByName != nil }.sorted { $0.cpu > $1.cpu }.prefix(8)
            .map { "\($0.name) ← \($0.launchedByName ?? "") \(Fmt.cpu($0.cpu))" }
        print("Started from apps: \(launched.joined(separator: ", "))")
        let pidName = Dictionary(uniqueKeysWithValues: apps.flatMap { app in app.pids.map { ($0, app.name) } })
        let awake = AwakeSampler.sample().map { reason -> String in
            let owner = reason.responsiblePID.flatMap { pidName[$0] }.map { " (from \($0))" } ?? ""
            let age = reason.since.map { ", \(Fmt.duration(Date().timeIntervalSince($0)))" } ?? ""
            return "\(reason.processName)\(owner)\(age)\(reason.preventsDisplaySleep ? ", display" : "")"
        }
        print("Keeping awake: \(awake.isEmpty ? "nothing" : awake.joined(separator: "; "))")
        let ports = ListeningPorts.sample().flatMap { pid, ports in ports.map { "\(pidName[pid] ?? "pid \(pid)"):\($0.port)\($0.isLocalOnly ? "" : "*")" } }.sorted()
        print("Listening: \(ports.joined(separator: ", "))")
        let docker = DockerSampler()
        _ = docker.sample()
        Thread.sleep(forTimeInterval: 1)
        if let snapshot = docker.sample() {
            let containers = snapshot.containers.map { "\($0.name) \(Fmt.cpu($0.cpu)) \(Fmt.memory($0.memory))" }
            print("Docker (\(snapshot.engine)): \(containers.isEmpty ? "no containers" : containers.joined(separator: ", "))")
        } else {
            print("Docker: not running")
        }
        print("Apple Intelligence: \(Assistant.status)\n")

        var report: StorageReport?
        if args.contains("--scan") {
            print("Scanning storage…")
            let start = Date()
            report = StorageScanner(thresholdBytes: 250_000_000).run { _ in }
            report?.save()   // the app picks this up on launch
            if let report {
                print("Scanned \(Fmt.count(report.fileCount)) files (\(Fmt.bytes(report.homeBytes))) in \(String(format: "%.1f", Date().timeIntervalSince(start)))s")
                print("Quick wins:")
                for item in report.reclaimables { print("  \(item.safe ? "✓" : "·") \(item.title): \(Fmt.bytes(item.size))") }
                print("Biggest files:")
                for item in report.bigFiles.prefix(10) { print("  \(Fmt.bytes(item.size).padding(toLength: 9, withPad: " ", startingAt: 0)) \(Fmt.path(item.path))") }
                let folders: [String] = report.folders.prefix(6).map { "\($0.name) \(Fmt.bytes($0.size))" }
                let bigApps: [String] = report.apps.prefix(5).map { "\($0.name) \(Fmt.bytes($0.size))" }
                print("Folders: \(folders.joined(separator: ", "))")
                print("Apps: \(bigApps.joined(separator: ", "))\n")
            }
        }

        let insights = InsightEngine().evaluate(InsightContext(
            now: Date(), cpuHistory: [cpu.total], memory: memory, disk: disk, power: power,
            apps: apps, upHistory: [], report: report ?? StorageReport.load(), bootTime: Sysctl.bootTime,
            load: cpu.load1, cores: ProcessInfo.processInfo.activeProcessorCount))
        let score = ChillScore.compute(cpuAverage: cpu.total, memory: memory, disk: disk, power: power,
                                       loadRatio: cpu.load1 / Double(max(ProcessInfo.processInfo.activeProcessorCount, 1)))
        print("Chill score: \(score.score) (\(score.label))")
        print(insights.isEmpty ? "No issues. All chill." : "Insights (sustained-load rules need the app running a while):")
        for insight in insights {
            print("  [\(insight.severity)] \(insight.title): \(insight.detail)")
        }
        exit(0)
    }

    /// `KeepItChill --snapshot <dir>` renders every tab offscreen with live data to PNGs, then exits.
    /// Used to check the UI without opening the menu bar.
    @MainActor
    static func snapshot(to directory: String) async {
        let store = AppStore.shared
        store.isSnapshot = true
        store.start()
        store.setVisible(true)
        try? await Task.sleep(for: .seconds(14))   // let history, processes and nettop fill in
        store.appSort = .cpu
        store.frozen = true   // offscreen windows come and go; don't let that count as the popover closing

        // What Apple Intelligence is given, and what it says, for checking answers against the data.
        try? store.brief().write(toFile: "\(directory)/brief.txt", atomically: true, encoding: .utf8)
        if store.aiReady {
            var log = ""
            let questions = CommandLine.arguments.contains("--ask-all") ? AskDetail.suggestions : [AskDetail.suggestions[0]]
            for question in questions {
                let start = Date()
                store.ask(question)
                while store.isAnswering { try? await Task.sleep(for: .milliseconds(200)) }
                log += "Q: \(question)\n\(store.conversation.last?.answer ?? "")\n(\(String(format: "%.1f", Date().timeIntervalSince(start))) s)\n\n"
            }
            for app in store.apps.sorted(by: { $0.cpu > $1.cpu }).prefix(2) {
                let start = Date()
                store.explain(app)
                while store.explanations[app.id]?.done != true { try? await Task.sleep(for: .milliseconds(200)) }
                log += "Explain \(app.name):\n\(store.explanations[app.id]?.text ?? "")\n(\(String(format: "%.1f", Date().timeIntervalSince(start))) s)\n\n"
                log += "Facts:\n\(store.appFacts(app))\n\n"
            }
            try? log.write(toFile: "\(directory)/ai.txt", atomically: true, encoding: .utf8)
        }

        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let suffix = appearance == .aqua ? "light" : "dark"
            for tab in Tab.allCases {
                store.tab = tab
                let content: AnyView = switch tab {
                case .overview: AnyView(OverviewView())
                case .apps: AnyView(AppsView())
                case .storage: AnyView(StorageView())
                case .settings: AnyView(SettingsView())
                }
                // The whole popover (header + first screen), then the full scrolling content.
                render(RootView().environment(store), width: DS.width, height: DS.height, appearance: appearance,
                       to: "\(directory)/\(tab.rawValue)-\(suffix).png")
                render(content.padding(14).frame(width: DS.width).fixedSize(horizontal: false, vertical: true).environment(store), width: DS.width, height: nil, appearance: appearance,
                       to: "\(directory)/\(tab.rawValue)-full-\(suffix).png")
            }

            // Every drill-down page, plus the page for the busiest app.
            store.tab = .overview
            var details: [(String, Detail)] = [("score", .score), ("cpu", .cpu), ("memory", .memory),
                                               ("disk", .disk), ("network", .network), ("power", .power),
                                               ("history", .history), ("ask", .ask)]
            if let busiest = store.apps.max(by: { $0.cpu < $1.cpu }) { details.append(("app", .app(busiest.id))) }
            if let launcher = store.apps.first(where: { app in store.apps.contains { $0.launchedBy == app.id } }) {
                details.append(("launcher", .app(launcher.id)))
            }
            for (name, detail) in details {
                store.path = [detail]
                render(RootView().environment(store), width: DS.width, height: DS.height, appearance: appearance,
                       to: "\(directory)/detail-\(name)-\(suffix).png")
                render(DetailView(detail: detail).padding(14).frame(width: DS.width).fixedSize(horizontal: false, vertical: true).environment(store),
                       width: DS.width, height: nil, appearance: appearance, to: "\(directory)/detail-\(name)-full-\(suffix).png")
            }
            store.path = []
        }
        exit(0)
    }

    @MainActor
    private static func render<V: View>(_ view: V, width: CGFloat, height: CGFloat?, appearance: NSAppearance.Name, to path: String) {
        let host = NSHostingView(rootView: view.background(DS.bg))
        host.appearance = NSAppearance(named: appearance)
        let fitting = height ?? host.fittingSize.height
        host.frame = NSRect(x: 0, y: 0, width: width, height: max(fitting, 100))
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

