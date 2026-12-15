import Foundation

/// The facts Apple Intelligence answers from. Built from what Keep It Chill measured, kept short (the on-device
/// model's whole context is about 8,000 tokens) and in plain words so the model doesn't have to decode anything.
/// What a question is about, so the model only sees the facts that matter for it (a small model wanders into
/// whatever it's given) and the app can offer the right page to open next.
enum AskTopic: CaseIterable {
    case speed, battery, memory, storage, awake, network, history, docker, heat, gpu

    private var keywords: [String] {
        switch self {
        case .speed: ["slow", "lag", "stutter", "fast", "speed", "cpu", "busy", "load", "sluggish", "beachball", "hang",
                      "freez", "frozen", "performance", "process", "app", "running", "using"]
        case .battery: ["battery", "energy", "power", "drain", "charg", "watt"]
        case .memory: ["memory", "ram", "swap", "pressure"]
        case .storage: ["space", "storage", "free up", "clean", "delete", "file", "cache", "folder", "disk full", "gb"]
        case .awake: ["awake", "sleep", "caffeinate", "insomnia"]
        case .network: ["network", "internet", "wifi", "wi-fi", "upload", "download", "bandwidth", "port", "connection"]
        case .history: ["today", "yesterday", "earlier", "week", "history", "last night", "this morning", "hours", "since", "lately"]
        case .docker: ["docker", "container"]
        case .heat: ["hot", "heat", "warm", "fan", "temperature", "thermal"]
        case .gpu: ["gpu", "graphics"]
        }
    }

    static func detect(_ question: String) -> Set<AskTopic> {
        let lower = question.lowercased()
        return Set(allCases.filter { topic in topic.keywords.contains { lower.contains($0) } })
    }
}

extension AppStore {
    /// Facts for a question. With no recognisable topic, everything.
    func brief(for question: String? = nil) -> String {
        let topics = question.map(AskTopic.detect) ?? []
        let all = topics.isEmpty
        func wants(_ wanted: AskTopic...) -> Bool { all || wanted.contains { topics.contains($0) } }

        var sections: [[String]] = [overviewFacts()]
        if wants(.speed, .heat, .gpu, .memory, .battery) { sections.append(cpuFacts(memory: wants(.speed, .memory), gpu: wants(.speed, .gpu, .heat))) }
        if wants(.battery, .heat, .speed) { sections.append(powerFacts()) }
        if wants(.awake, .battery) { sections.append(awakeFacts()) }
        if wants(.network) { sections.append(networkFacts()) }
        if wants(.docker, .speed, .memory) { sections.append(dockerFacts()) }
        if wants(.storage) { sections.append(storageFacts()) }
        if wants(.history) {
            let today = historySummary(.day)
            sections.append(today.recordedMinutes >= 10 ? historyFacts(today, heading: "Last 24 hours").components(separatedBy: "\n")
                : ["Earlier today: unknown. Keep It Chill only has \(today.recordedMinutes) minutes of history so far."])
        }
        if all {
            let alerts = insights.prefix(4).map { "- \($0.title). \($0.detail)" }
            if !alerts.isEmpty { sections.append(["Keep It Chill's current alerts:"] + alerts) }
        }
        return sections.filter { !$0.isEmpty }.map { $0.joined(separator: "\n") }.joined(separator: "\n\n")
    }

    /// Pages worth opening after an answer, picked by the app rather than the model.
    func links(for question: String) -> [InsightButton] {
        let topics = AskTopic.detect(question)
        var links: [InsightButton] = []
        func add(_ label: String, _ action: InsightAction) {
            if !links.contains(where: { $0.action == action }) { links.append(InsightButton(label: label, action: action)) }
        }
        if topics.contains(.awake) || topics.contains(.battery) { add(power.hasBattery ? "Battery" : "Power", .openDetail(.power)) }
        if topics.contains(.speed) || topics.contains(.heat) { add("Apps by CPU", .showApps(.cpu)) }
        if topics.contains(.memory) { add("Memory", .openDetail(.memory)) }
        if topics.contains(.gpu) { add("CPU and GPU", .openDetail(.cpu)) }
        if topics.contains(.network) { add("Network", .openDetail(.network)) }
        if topics.contains(.storage) { add("Storage", .showTab(.storage)) }
        if topics.contains(.history) { add("History", .openDetail(.history)) }
        if topics.contains(.docker), let app = apps.first(where: isDocker) { add(app.name, .openDetail(.app(app.id))) }
        return Array(links.prefix(3))
    }

    private func overviewFacts() -> [String] {
        var lines: [String] = []
        let time = Date().formatted(date: .abbreviated, time: .shortened)
        lines.append("Time: \(time). Mac: \(machine.chip), \(coreCount) cores, \(Fmt.memory(memory.total)) memory, \(machine.osVersion).")
        lines.append("Health score: \(chill.score) out of 100 (\(chill.label)). Scale: 85+ chill, 65 to 84 warm, 40 to 64 toasty, under 40 on fire.")
        let factors = chillFactors.filter { $0.penalty >= 1 }.map { "\($0.title.lowercased()) −\(Int($0.penalty.rounded())) (\($0.value))" }
        if !factors.isEmpty { lines.append("Score lowered by: \(factors.joined(separator: ", ")).") }
        return lines
    }

    private func cpuFacts(memory includeMemory: Bool, gpu includeGPU: Bool) -> [String] {
        var lines: [String] = []
        let loadRatio = cpu.load1 / Double(max(coreCount, 1))
        lines.append(String(format: "CPU: %@ busy. Load %.1f (tasks waiting for %d cores; above %d means things queue).",
                            Fmt.percent(cpuHistory.suffix(5).average), cpu.load1, coreCount, coreCount)
                     + (loadRatio >= 2 ? " Overloaded." : ""))
        lines.append("Busiest apps right now (CPU is % of one core, so \(coreCount * 100)% would be every core):")
        for app in apps.sorted(by: { $0.cpu > $1.cpu }).prefix(5) where app.cpu >= 1 {
            lines.append("- " + appLine(app))
        }
        if includeMemory {
            lines.append("Memory: \(Fmt.memory(memory.used)) of \(Fmt.memory(memory.total)) in use, pressure \(memory.pressure.plainLabel.lowercased()), swap \(Fmt.memory(memory.swapUsed)).")
            lines.append("Biggest apps by memory: " + apps.sorted { $0.memory > $1.memory }.prefix(4)
                .map { "\($0.name) \(Fmt.memory($0.memory))" }.joined(separator: ", ") + ".")
            lines.append("Disk activity: reading \(Fmt.rate(disk.readRate)), writing \(Fmt.rate(disk.writeRate)).")
        }
        if includeGPU, gpuMeasured {
            let users = appGPU.sorted { $0.value > $1.value }.prefix(3).filter { $0.value >= 0.02 }
                .map { "\(appName($0.key)) \(Fmt.percent($0.value))" }
            let named = users.joined(separator: ", ")
            lines.append("GPU: \(Fmt.percent(gpu ?? 0)) busy" + (named.isEmpty ? "." : ", mostly " + named + "."))
        }
        return lines
    }

    private func powerFacts() -> [String] {
        var lines = ["Temperature: \(power.thermal.plainLabel.lowercased())."]
        if power.hasBattery {
            var line = "Battery \(power.percent)%, \(power.isCharging ? "charging" : power.onAC ? "plugged in" : "on battery")"
            if let watts = power.systemWatts, watts > 0 { line += String(format: ", the whole Mac drawing %.0f W", watts) }
            if let minutes = power.minutesRemaining, !power.onAC { line += ", about \(Fmt.minutes(minutes)) left" }
            lines.append(line + ".")
        }
        let draining = apps.filter { $0.hasEnergy && $0.energyW >= 0.05 }.sorted { $0.energyW > $1.energyW }.prefix(4)
        if !draining.isEmpty {
            lines.append("Apps using the most energy: " + draining.map { String(format: "%@ %.1f W", $0.name, $0.energyW) }
                .joined(separator: ", ") + ". (macOS doesn't report its own processes.)")
        }
        return lines
    }

    private func awakeFacts() -> [String] {
        let reasons = awake.filter { !$0.isExpected }
        guard !reasons.isEmpty else { return ["Keeping the Mac awake: nothing."] }
        return ["Keeping the Mac awake (\(reasons.count)):"] + reasons.prefix(5).map { reason in
            let age = reason.since.map { Date().timeIntervalSince($0) }
            let since = age.map { $0 < 60 ? ", just started" : " for \(Fmt.duration($0))" } ?? ""
            return "- \(awakeName(reason))\(since): \(reason.reason)"
        }
    }

    private func networkFacts() -> [String] {
        var lines: [String] = []
        if networkMeasured {
            lines.append("Network: down \(Fmt.rate(network.downRate)), up \(Fmt.rate(network.upRate)).")
            let busiest = appNetwork.sorted { $0.value.total > $1.value.total }.prefix(3).filter { $0.value.total > 1000 }
            if !busiest.isEmpty {
                lines.append("Busiest on the network: " + busiest.map { "\(appName($0.key)) ↓\(Fmt.rate($0.value.down)) ↑\(Fmt.rate($0.value.up))" }.joined(separator: ", ") + ".")
            }
        }
        let listening = portsByApp().prefix(6)
        if !listening.isEmpty {
            lines.append("Listening for connections: " + listening.map { "\($0.name) on port \($0.ports.map(String.init).joined(separator: ", "))" }.joined(separator: "; ") + ".")
        }
        return lines
    }

    private func dockerFacts() -> [String] {
        guard let docker, !docker.containers.isEmpty else { return [] }
        return ["Docker containers (\(docker.engine)):"] + docker.containers.prefix(6).map {
            "- \($0.name) (\($0.shortImage)): \(Fmt.cpu($0.cpu)) CPU, \(Fmt.memory($0.memory)), \($0.status)"
        }
    }

    private func storageFacts() -> [String] {
        var lines = ["Disk: \(Fmt.bytes(disk.available)) free of \(Fmt.bytes(disk.total))."]
        guard let report else { return lines + ["No storage scan yet; one can be started in the Storage tab."] }
        let safe = report.reclaimables.filter(\.safe).reduce(Int64(0)) { $0 + $1.size }
        lines.append("Storage scan (\(Fmt.ago(report.scannedAt))): \(Fmt.bytes(safe)) can be cleared safely.")
        for item in report.reclaimables.prefix(5) {
            lines.append("- \(item.title): \(Fmt.bytes(item.size))" + (item.safe ? ", safe to clear" : ", check before deleting"))
        }
        if !report.bigFiles.isEmpty {
            lines.append("Biggest files: " + report.bigFiles.prefix(3).map { "\($0.name) \(Fmt.bytes($0.size))" }.joined(separator: ", ") + ".")
        }
        return lines
    }

    func appName(_ id: String) -> String { apps.first { $0.id == id }?.name ?? DetailBar.name(fromID: id) }

    func isDocker(_ app: AppUsage) -> Bool {
        app.name == "Docker" || app.name == "OrbStack" || app.name == "Colima" || app.name.hasPrefix("com.docker")
    }

    private func appLine(_ app: AppUsage) -> String {
        var parts = ["\(app.name): \(Fmt.cpu(app.cpu)) CPU, \(Fmt.memory(app.memory))"]
        if app.processCount > 1 { parts.append("\(app.processCount) processes") }
        if let by = app.launchedByName { parts.append("started from \(by)") }
        if app.isSystem { parts.append("part of macOS") }
        return parts.joined(separator: ", ")
    }

    /// The apps listening on TCP ports (dev servers, databases…), excluding macOS's own services.
    func portsByApp() -> [(id: String, name: String, ports: [Int])] {
        var byApp: [String: Set<Int>] = [:]
        for (pid, ports) in self.ports {
            guard let id = pidToApp[pid], let app = apps.first(where: { $0.id == id }), !app.isSystem else { continue }
            byApp[id, default: []].formUnion(ports.map(\.port))
        }
        return byApp.map { (id: $0.key, name: appName($0.key), ports: $0.value.sorted()) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Everything known about one app, for "Explain".
    func appFacts(_ app: AppUsage) -> String {
        var lines: [String] = []
        lines.append("Name: \(app.name)")
        if let path = app.appPath ?? processes.first(where: { $0.appID == app.id })?.path { lines.append("Path: \(path)") }
        if app.isSystem { lines.append("It is part of macOS.") }
        if let by = app.launchedByName { lines.append("Started from: \(by)") }
        if let started = app.startedAt { lines.append("Running for: \(Fmt.duration(Date().timeIntervalSince(started)))") }
        lines.append("Right now: \(Fmt.cpu(app.cpu)) CPU (of \(coreCount * 100)% for all cores), \(Fmt.memory(app.memory)) memory, \(app.processCount) process\(app.processCount == 1 ? "" : "es").")
        if app.hasEnergy { lines.append(String(format: "Energy: %.1f W", app.energyW)) }
        if let share = appGPU[app.id], share >= 0.01 { lines.append("GPU: \(Fmt.percent(share))") }
        if app.diskWrite + app.diskRead > 100_000 {
            lines.append("Disk: reading \(Fmt.rate(app.diskRead)), writing \(Fmt.rate(app.diskWrite))")
        }
        let own = processes.filter { $0.appID == app.id }.sorted { $0.cpu > $1.cpu }
        if !own.isEmpty {
            lines.append("Processes:")
            for process in own.prefix(6) {
                var line = "- \(process.name): \(Fmt.cpu(process.cpu)) CPU, \(Fmt.memory(process.memory))"
                if process.isOwn, let command = ProcessInspector.commandLine(process.pid) {
                    line += ", command: \(String(command.prefix(160)))"
                }
                lines.append(line)
            }
        }
        let listening = own.flatMap { ports[$0.pid] ?? [] }.map(\.port)
        if !listening.isEmpty { lines.append("Listening on ports: \(Set(listening).sorted().map(String.init).joined(separator: ", "))") }
        if let note = ProcessGlossary.explain(app.name) { lines.append("Known: \(note)") }
        lines.append("For scale: under 30% CPU is light, 30 to 150% is busy, over 150% for long is heavy. "
                     + "Memory over 4 GB is a lot for one app on a \(Fmt.memory(memory.total)) Mac. Disk under 50 MB/s is ordinary.")
        if let hog = appHistory(app.id) {
            lines.append(String(format: "Last 24 hours: used about %.0f core-minutes of CPU over %d minutes seen, peak memory %@.",
                                hog.coreMinutes, hog.minutes, Fmt.memory(UInt64(hog.peakMemoryMB * 1e6))))
        }
        if isDocker(app), let docker, !docker.containers.isEmpty {
            lines.append("Its containers: " + docker.containers.prefix(5).map { "\($0.name) (\(Fmt.cpu($0.cpu)) CPU)" }.joined(separator: ", "))
        }
        return lines.joined(separator: "\n")
    }

    func historyFacts(_ summary: HistorySummary, heading: String? = nil) -> String {
        var lines: [String] = []
        let hours = Double(summary.recordedMinutes) / 60
        lines.append("\(heading ?? summary.range.rawValue.capitalized) (\(String(format: "%.1f", hours)) hours recorded while the Mac was awake):")
        if let average = summary.averageScore {
            var line = "Average health score \(Int(average.rounded()))"
            if let lowest = summary.lowestScore, let at = summary.lowestAt {
                line += ", lowest \(lowest) at \(at.formatted(date: summary.range == .week ? .abbreviated : .omitted, time: .shortened))"
            }
            lines.append(line + ".")
        }
        if !summary.hogs.isEmpty {
            lines.append("Most CPU time: " + summary.hogs.prefix(4).map {
                String(format: "%@ (%.0f core-minutes, %@ CPU on average)", $0.name, $0.coreMinutes, Fmt.cpu($0.averageCPU))
            }.joined(separator: ", ") + ".")
        }
        if !summary.gpuHogs.isEmpty {
            lines.append("Most GPU time: " + summary.gpuHogs.prefix(2).map { String(format: "%@ (%.0f minutes)", $0.name, $0.gpuMinutes) }.joined(separator: ", ") + ".")
        }
        if let biggest = summary.memoryHogs.first {
            lines.append("Most memory: \(biggest.name), up to \(Fmt.memory(UInt64(biggest.peakMemoryMB * 1e6))).")
        }
        if summary.moments.isEmpty {
            lines.append("No rough patches.")
        } else {
            lines.append("Rough patches:")
            for moment in summary.moments.prefix(5) {
                let when = moment.start.formatted(date: summary.range == .week ? .abbreviated : .omitted, time: .shortened)
                let length = Fmt.duration(moment.end.timeIntervalSince(moment.start))
                let extra = moment.also.map(\.rawValue).joined(separator: ", ")
                lines.append("- \(when), \(length): \(moment.title.lowercased()), \(moment.peak)" + (extra.isEmpty ? "" : ", also \(extra)")
                             + ", score down to \(moment.lowestScore)" + (moment.culprit.map { ", mostly \($0)" } ?? ""))
            }
        }
        return lines.joined(separator: "\n")
    }
}
