import Foundation

/// One minute of the Mac's life, kept on disk for a week so the app can look back. Short keys keep each line small.
struct MinuteRecord: Codable {
    var t: Int                 // start of the minute, seconds since 1970
    var score: Int
    var cpu: Double            // 0...1
    var load: Double
    var mem: Double            // 0...1 in use
    var pres: Int              // memory pressure, MemoryPressure raw value
    var swap: Double           // GB
    var gpu: Double            // 0...1
    var dr: Double             // disk read, bytes/s
    var dw: Double             // disk write, bytes/s
    var nd: Double             // network down, bytes/s
    var nu: Double             // network up, bytes/s
    var heat: Int              // ProcessInfo.ThermalState raw value, the worst in the minute
    var batt: Int?
    var ac: Bool?
    var apps: [AppMinute]

    var date: Date { Date(timeIntervalSince1970: TimeInterval(t)) }
}

struct AppMinute: Codable {
    var id: String
    var n: String              // name
    var c: Double              // average CPU, % of one core
    var m: Double              // average memory, MB
    var g: Double?             // GPU share, 0...1
}

/// Collects every sample in the current minute, then becomes a `MinuteRecord`.
struct MinuteAccumulator {
    let minute: Int
    private var samples = 0
    private var score = 0.0, cpu = 0.0, load = 0.0, mem = 0.0, gpu = 0.0
    private var dr = 0.0, dw = 0.0, nd = 0.0, nu = 0.0
    private var swap = 0.0, pressure = 1, heat = 0
    private var battery: Int?, onAC: Bool?
    private var processSamples = 0, gpuSamples = 0
    private var appCPU: [String: Double] = [:], appMemory: [String: Double] = [:], appGPU: [String: Double] = [:]
    private var names: [String: String] = [:]

    init(minute: Int) { self.minute = minute }

    mutating func add(score: Int, cpu: CPUSnapshot, memory: MemorySnapshot, gpu: Double?, disk: DiskSnapshot,
                      network: NetworkSnapshot, power: PowerSnapshot) {
        samples += 1
        self.score += Double(score)
        self.cpu += cpu.total
        load += cpu.load1
        mem += memory.usedFraction
        self.gpu += gpu ?? 0
        dr += disk.readRate
        dw += disk.writeRate
        nd += network.downRate
        nu += network.upRate
        swap = Double(memory.swapUsed) / 1e9
        pressure = max(pressure, memory.pressure.rawValue)
        heat = max(heat, power.thermal.rawValue)
        if power.hasBattery { battery = power.percent; onAC = power.onAC }
    }

    mutating func add(apps: [AppUsage]) {
        processSamples += 1
        for app in apps where app.cpu >= 0.5 || app.memory >= 200_000_000 {
            appCPU[app.id, default: 0] += app.cpu
            appMemory[app.id, default: 0] += Double(app.memory) / 1e6
            names[app.id] = app.name
        }
    }

    mutating func add(gpu shares: [String: Double], names known: [String: String]) {
        gpuSamples += 1
        for (id, share) in shares where share >= 0.005 {
            appGPU[id, default: 0] += share
            if names[id] == nil, let name = known[id] { names[id] = name }
        }
    }

    func record() -> MinuteRecord? {
        guard samples > 0 else { return nil }
        let n = Double(samples)
        let p = Double(max(processSamples, 1)), g = Double(max(gpuSamples, 1))
        // The minute's notable apps: the busiest by CPU and by GPU, plus the biggest by memory.
        let byCPU = appCPU.sorted { $0.value > $1.value }.prefix(6).map(\.key)
        let byMemory = appMemory.sorted { $0.value > $1.value }.prefix(3).map(\.key)
        let byGPU = appGPU.sorted { $0.value > $1.value }.prefix(2).map(\.key)
        var seen = Set<String>()
        let ids = (byCPU + byMemory + byGPU).filter { seen.insert($0).inserted }
        let apps = ids.map { id in
            AppMinute(id: id, n: names[id] ?? id, c: ((appCPU[id] ?? 0) / p * 10).rounded() / 10,
                      m: ((appMemory[id] ?? 0) / p).rounded(), g: appGPU[id].map { ($0 / g * 1000).rounded() / 1000 })
        }
        func r(_ value: Double, _ places: Double = 1000) -> Double { (value * places).rounded() / places }
        return MinuteRecord(t: minute, score: Int((score / n).rounded()), cpu: r(cpu / n), load: r(load / n, 100),
                            mem: r(mem / n), pres: pressure, swap: r(swap, 100), gpu: r(self.gpu / n),
                            dr: (dr / n).rounded(), dw: (dw / n).rounded(), nd: (nd / n).rounded(), nu: (nu / n).rounded(),
                            heat: heat, batt: battery, ac: onAC, apps: apps)
    }
}

/// A file per day of JSON lines in Application Support. Everything stays on this Mac.
final class HistoryStore: @unchecked Sendable {  // file access is serialised on `queue`
    static let keepDays = 7
    private let queue = DispatchQueue(label: "KeepItChill.history", qos: .utility)
    private let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("KeepItChill/History", isDirectory: true)
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    func append(_ record: MinuteRecord) {
        queue.async { [directory] in
            guard var line = try? JSONEncoder().encode(record) else { return }
            line.append(0x0A)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(Self.dayFormatter.string(from: record.date) + ".jsonl")
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: line)
            } else {
                try? line.write(to: url)
            }
        }
    }

    /// Records from `start` onwards, oldest first. Reads only the day files it needs.
    func load(since start: Date, completion: @escaping @Sendable ([MinuteRecord]) -> Void) {
        queue.async { [directory] in
            var records: [MinuteRecord] = []
            let decoder = JSONDecoder()
            var day = Calendar.current.startOfDay(for: start)
            let cutoff = Int(start.timeIntervalSince1970)
            while day <= Date() {
                let url = directory.appendingPathComponent(Self.dayFormatter.string(from: day) + ".jsonl")
                if let data = try? Data(contentsOf: url) {
                    for line in data.split(separator: 0x0A) {
                        if let record = try? decoder.decode(MinuteRecord.self, from: line), record.t >= cutoff { records.append(record) }
                    }
                }
                day = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? Date.distantFuture
            }
            completion(records.sorted { $0.t < $1.t })
        }
    }

    func prune() {
        queue.async { [directory] in
            guard let cutoff = Calendar.current.date(byAdding: .day, value: -(Self.keepDays + 1), to: Date()),
                  let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
            for file in files where file.pathExtension == "jsonl" {
                if let day = Self.dayFormatter.date(from: file.deletingPathExtension().lastPathComponent), day < cutoff {
                    try? FileManager.default.removeItem(at: file)
                }
            }
        }
    }

    func clear() {
        queue.async { [directory] in try? FileManager.default.removeItem(at: directory) }
    }

    /// Bytes on disk, for Settings.
    func size() -> Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
}

// MARK: - Looking back

enum HistoryRange: String, CaseIterable, Identifiable, Hashable {
    case day = "24 hours", week = "7 days"
    var id: String { rawValue }
    var seconds: TimeInterval { self == .day ? 86_400 : 7 * 86_400 }
    var buckets: Int { self == .day ? 48 : 56 }        // 30 minutes, or 3 hours
}

struct AppHog: Identifiable {
    let id: String
    let name: String
    /// CPU spent, in "core-minutes": 60 means one core kept fully busy for an hour.
    var coreMinutes: Double
    var minutes: Int
    var peakMemoryMB: Double
    var gpuMinutes: Double
    var averageCPU: Double { minutes > 0 ? coreMinutes / Double(minutes) * 100 : 0 }
}

struct Moment: Identifiable {
    /// In order of importance: a stretch that was both hot and overloaded is called "Running hot".
    enum Kind: String, CaseIterable { case hot, overloaded, memory, swap, struggling }
    let kind: Kind
    var also: [Kind] = []
    let start: Date
    let end: Date
    var culprit: String?
    var peak: String
    var lowestScore: Int
    var id: String { "\(kind.rawValue)-\(start.timeIntervalSince1970)" }

    var title: String {
        switch kind {
        case .overloaded: "Overloaded"
        case .hot: "Running hot"
        case .memory: "Memory tight"
        case .swap: "Heavy swapping"
        case .struggling: "Score dropped"
        }
    }

    var symbol: String {
        switch kind {
        case .overloaded: "gauge.with.dots.needle.100percent"
        case .hot: "thermometer.high"
        case .memory: "memorychip"
        case .swap: "arrow.left.arrow.right"
        case .struggling: "chart.line.downtrend.xyaxis"
        }
    }
}

struct HistorySummary {
    var range: HistoryRange
    var recordedMinutes = 0
    var averageScore: Double?
    var lowestScore: Int?
    var lowestAt: Date?
    var score: [Double?] = []
    var cpu: [Double?] = []
    var memory: [Double?] = []
    var gpu: [Double?] = []
    var swap: [Double?] = []
    var hogs: [AppHog] = []
    var memoryHogs: [AppHog] = []
    var gpuHogs: [AppHog] = []
    var moments: [Moment] = []

    static func build(_ records: [MinuteRecord], range: HistoryRange, cores: Int, now: Date = Date()) -> HistorySummary {
        var summary = HistorySummary(range: range)
        let start = now.addingTimeInterval(-range.seconds)
        let inRange = records.filter { $0.date >= start }
        summary.recordedMinutes = inRange.count
        guard !inRange.isEmpty else { return summary }

        summary.averageScore = Double(inRange.reduce(0) { $0 + $1.score }) / Double(inRange.count)
        if let lowest = inRange.min(by: { $0.score < $1.score }) {
            summary.lowestScore = lowest.score
            summary.lowestAt = lowest.date
        }

        // Timelines: average each bucket; empty buckets stay nil so gaps show as gaps.
        let width = range.seconds / Double(range.buckets)
        var buckets = [[MinuteRecord]](repeating: [], count: range.buckets)
        for record in inRange {
            let index = min(range.buckets - 1, max(0, Int(record.date.timeIntervalSince(start) / width)))
            buckets[index].append(record)
        }
        func series(_ value: (MinuteRecord) -> Double) -> [Double?] {
            buckets.map { $0.isEmpty ? nil : $0.reduce(0) { $0 + value($1) } / Double($0.count) }
        }
        summary.score = series { Double($0.score) }
        summary.cpu = series(\.cpu)
        summary.memory = series(\.mem)
        summary.gpu = series(\.gpu)
        summary.swap = series(\.swap)

        // Apps, by the CPU time they used.
        var hogs: [String: AppHog] = [:]
        for record in inRange {
            for app in record.apps {
                var hog = hogs[app.id] ?? AppHog(id: app.id, name: app.n, coreMinutes: 0, minutes: 0, peakMemoryMB: 0, gpuMinutes: 0)
                hog.coreMinutes += app.c / 100
                hog.minutes += 1
                hog.peakMemoryMB = max(hog.peakMemoryMB, app.m)
                hog.gpuMinutes += app.g ?? 0
                hogs[app.id] = hog
            }
        }
        summary.hogs = hogs.values.filter { $0.coreMinutes >= 0.5 }.sorted { $0.coreMinutes > $1.coreMinutes }
        summary.memoryHogs = hogs.values.sorted { $0.peakMemoryMB > $1.peakMemoryMB }
        summary.gpuHogs = hogs.values.filter { $0.gpuMinutes >= 0.5 }.sorted { $0.gpuMinutes > $1.gpuMinutes }
        summary.moments = moments(inRange, cores: max(cores, 1))
        return summary
    }

    private static func kinds(_ record: MinuteRecord, cores: Int) -> [Moment.Kind] {
        Moment.Kind.allCases.filter { kind in
            switch kind {
            case .hot: record.heat >= ProcessInfo.ThermalState.serious.rawValue
            case .overloaded: record.load / Double(cores) >= 4
            case .memory: record.pres >= MemoryPressure.warning.rawValue
            case .swap: record.swap >= 4
            case .struggling: record.score < 40
            }
        }
    }

    /// Stretches of trouble: at least 3 troubled minutes, bridging lulls of up to 5 minutes,
    /// so one long build reads as one rough patch rather than several.
    private static func moments(_ records: [MinuteRecord], cores: Int) -> [Moment] {
        var result: [Moment] = []
        var run: [MinuteRecord] = []
        var seen: [Moment.Kind: Int] = [:]
        func flush() {
            defer { run.removeAll(); seen.removeAll() }
            guard run.count >= 3, let first = run.first, let last = run.last else { return }
            let ordered = Moment.Kind.allCases.filter { (seen[$0] ?? 0) >= 2 }
            guard let kind = ordered.first ?? seen.max(by: { $0.value < $1.value })?.key else { return }
            result.append(Moment(kind: kind, also: Array(ordered.dropFirst()), start: first.date,
                                 end: last.date.addingTimeInterval(60), culprit: culprit(run),
                                 peak: peakText(kind, run), lowestScore: run.map(\.score).min() ?? 0))
        }
        for record in records {
            let matched = kinds(record, cores: cores)
            if let last = run.last, record.t - last.t > 300 { flush() }
            guard !matched.isEmpty else { continue }
            run.append(record)
            for kind in matched { seen[kind, default: 0] += 1 }
        }
        flush()
        return result.sorted { $0.start > $1.start }
    }

    private static func culprit(_ run: [MinuteRecord]) -> String? {
        var cpu: [String: (name: String, total: Double)] = [:]
        for record in run {
            for app in record.apps { cpu[app.id, default: (app.n, 0)].total += app.c }
        }
        guard let top = cpu.values.max(by: { $0.total < $1.total }), top.total > 0 else { return nil }
        return "\(top.name) (\(Fmt.cpu(top.total / Double(run.count))) CPU)"
    }

    private static func peakText(_ kind: Moment.Kind, _ run: [MinuteRecord]) -> String {
        switch kind {
        case .overloaded: String(format: "load up to %.0f", run.map(\.load).max() ?? 0)
        case .hot: (ProcessInfo.ThermalState(rawValue: run.map(\.heat).max() ?? 0)?.plainLabel ?? "hot").lowercased() == "throttling"
            ? "throttling to cool down" : "hot enough to slow down"
        case .memory: "memory pressure \(MemoryPressure(rawValue: run.map(\.pres).max() ?? 1)?.plainLabel.lowercased() ?? "high")"
        case .swap: String(format: "up to %.1f GB swap", run.map(\.swap).max() ?? 0)
        case .struggling: "score down to \(run.map(\.score).min() ?? 0)"
        }
    }
}

extension Collection where Element == Double? {
    /// The values with gaps removed, for places that can't draw gaps.
    var filled: [Double] { compactMap { $0 } }
}
