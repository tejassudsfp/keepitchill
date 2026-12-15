import SwiftUI

enum Nav {
    static let animation = Animation.snappy(duration: 0.24)
}

extension ProcessInfo.ThermalState {
    var plainLabel: String {
        switch self {
        case .nominal: "Cool"
        case .fair: "Warm"
        case .serious: "Hot"
        case .critical: "Throttling"
        @unknown default: "Unknown"
        }
    }
}

extension MemoryPressure {
    var plainLabel: String {
        switch self {
        case .normal: "Normal"
        case .warning: "Tight"
        case .critical: "Critical"
        }
    }
}

// MARK: - Chrome

/// Back button and title above a drill-down page. Esc goes back too.
struct DetailBar: View {
    @Environment(AppStore.self) private var store
    let detail: Detail

    var body: some View {
        HStack(spacing: 8) {
            IconButton(symbol: "chevron.left", help: "Back") { goBack() }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.dsHeadline).foregroundStyle(DS.text).lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.dsCaption).foregroundStyle(DS.text3).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 0)
            Button("", action: goBack)
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
        }
    }

    private func goBack() {
        withAnimation(Nav.animation) { store.back() }
    }

    private var title: String {
        switch detail {
        case .score: "Health score"
        case .cpu: "CPU and GPU"
        case .memory: "Memory"
        case .disk: "Disk"
        case .network: "Network"
        case .power: store.power.hasBattery ? "Battery" : "Power"
        case .history: "History"
        case .ask: "Ask your Mac"
        case .app(let id): store.apps.first { $0.id == id }?.name ?? Self.name(fromID: id)
        }
    }

    private var subtitle: String? {
        switch detail {
        case .score: "\(store.chill.score) of 100 · \(store.chill.label)"
        case .cpu: "\(store.machine.chip) · \(coreSummary)"
        case .memory: "\(Fmt.memory(store.memory.total)) installed"
        case .disk: store.disk.volumeName
        case .network: "Live traffic and the apps behind it"
        case .power: "Heat: \(store.power.thermal.plainLabel)"
        case .history: "How your Mac has been doing"
        case .ask: "Answered on this Mac by Apple Intelligence"
        case .app(let id):
            if let app = store.apps.first(where: { $0.id == id }) { Fmt.path(app.appPath ?? app.executablePath) } else { "Not running" }
        }
    }

    private var coreSummary: String {
        let m = store.machine
        if m.performanceCores > 0, m.efficiencyCores > 0 {
            return "\(m.performanceCores) performance + \(m.efficiencyCores) efficiency cores"
        }
        return "\(store.coreCount) cores"
    }

    /// App ids are the app's path, or "proc:<name>" for standalone processes.
    static func name(fromID id: String) -> String {
        if id.hasPrefix("proc:") { return String(id.dropFirst(5)) }
        return ((id as NSString).lastPathComponent as NSString).deletingPathExtension
    }
}

struct DetailView: View {
    let detail: Detail

    var body: some View {
        switch detail {
        case .score: ScoreDetail()
        case .cpu: CPUDetail()
        case .memory: MemoryDetail()
        case .disk: DiskDetail()
        case .network: NetworkDetail()
        case .power: PowerDetail()
        case .history: HistoryDetail()
        case .ask: AskDetail()
        case .app(let id): AppDetail(id: id)
        }
    }
}

// MARK: - Building blocks

struct DetailCard<Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.dsHeadline).foregroundStyle(DS.text)
                    Spacer(minLength: 8)
                    if let note {
                        Text(note).font(.dsCaption).foregroundStyle(DS.text3).lineLimit(1)
                    }
                }
                content()
            }
        }
    }
}

struct ChartSeries {
    let values: [Double]
    let color: Color
    var filled = true
}

/// A larger trend line with light gridlines, a scale label and a "now" marker.
struct Chart: View {
    let series: [ChartSeries]
    let top: Double
    var scale: String?
    var height: CGFloat = 68

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    Hairline()
                    Spacer(minLength: 0)
                    Hairline()
                    Spacer(minLength: 0)
                    Hairline()
                }
                ForEach(series.indices, id: \.self) { index in
                    Sparkline(values: series[index].values, color: series[index].color, maxValue: top,
                              filled: series[index].filled)
                }
            }
            .frame(height: height)
            HStack {
                Text("Recent").font(.system(size: 9.5)).foregroundStyle(DS.text3)
                Spacer()
                if let scale {
                    Text("Top of chart: \(scale)").font(.system(size: 9.5)).foregroundStyle(DS.text3)
                    Spacer()
                }
                Text("Now").font(.system(size: 9.5)).foregroundStyle(DS.text3)
            }
        }
    }
}

struct StatBlock: View {
    let label: String
    let value: String
    var unit: String?
    var caption: String?
    var color: Color = DS.text

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Overline(text: label)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.dsMetric)
                    .foregroundStyle(color)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let unit {
                    Text(unit).font(.dsCaption).foregroundStyle(DS.text3).lineLimit(1)
                }
            }
            if let caption {
                Text(caption).font(.dsCaption).foregroundStyle(DS.text3).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct InfoItem: Identifiable {
    let label: String
    let value: String
    var note: String?
    var status: Status?
    var id: String { label }
}

struct InfoList: View {
    let items: [InfoItem]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Hairline() }
                InfoRow(item: item)
            }
        }
    }
}

struct InfoRow: View {
    let item: InfoItem

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.label).font(.dsBody).foregroundStyle(DS.text2)
                if let note = item.note {
                    Text(note).font(.dsCaption).foregroundStyle(DS.text3).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if let status = item.status, status != .good {
                Circle().fill(status.color).frame(width: 6, height: 6)
            }
            Text(item.value)
                .font(.dsValue)
                .foregroundStyle(item.status?.valueColor ?? DS.text)
                .monospacedDigit()
                .lineLimit(1)
        }
        .padding(.vertical, 7)
    }
}

struct Explainer: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.dsCaption)
            .foregroundStyle(DS.text2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct SwatchRow: View {
    let color: Color
    let label: String
    let value: String
    var note: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.dsBodyMedium).foregroundStyle(DS.text)
                if let note { Text(note).font(.dsCaption).foregroundStyle(DS.text3) }
            }
            Spacer(minLength: 8)
            Text(value).font(.dsValue).foregroundStyle(DS.text).monospacedDigit()
        }
        .padding(.vertical, 5)
    }
}

/// A ranked list of apps; each row opens that app's page.
struct TopAppsCard: View {
    let title: String
    let apps: [AppUsage]
    let measure: (AppUsage) -> Double
    let primary: (AppUsage) -> String
    var secondary: ((AppUsage) -> String)?
    var empty = "Nothing to show yet."
    var allSort: AppSort?
    var footnote: String?
    @Environment(AppStore.self) private var store

    var body: some View {
        let top = max(apps.map(measure).max() ?? 0, 0.000_001)
        Surface(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                CardHeader(title: title) {
                    if let allSort {
                        Button {
                            store.appSort = allSort
                            store.tab = .apps
                        } label: {
                            HStack(spacing: 3) {
                                Text("All apps")
                                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                            }
                        }
                        .buttonStyle(.ds(.ghost))
                    }
                }
                .frame(minHeight: 24)
                .padding(.horizontal, 10)
                .padding(.top, 10)
                .padding(.bottom, 2)

                if apps.isEmpty {
                    Text(empty)
                        .font(.dsBody)
                        .foregroundStyle(DS.text2)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                } else {
                    ForEach(apps) { app in
                        AppLinkRow(app: app, fraction: measure(app) / top, primary: primary(app), secondary: secondary?(app))
                    }
                }
                if let footnote {
                    Text(footnote)
                        .font(.dsCaption)
                        .foregroundStyle(DS.text3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10)
                        .padding(.top, 6)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 8)
        }
    }
}

struct AppLinkRow: View {
    let app: AppUsage
    let fraction: Double
    let primary: String
    let secondary: String?
    @Environment(AppStore.self) private var store

    var body: some View {
        Button {
            withAnimation(Nav.animation) { store.open(.app(app.id)) }
        } label: {
            HStack(spacing: 10) {
                FileIcon(path: app.appPath, fallback: app.isSystem ? "gearshape.2" : "terminal", size: 22)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 4) {
                        Text(app.name).font(.dsBodyMedium).foregroundStyle(DS.text).lineLimit(1)
                        if app.processCount > 1 {
                            Text("×\(app.processCount)").font(.dsCaption).foregroundStyle(DS.text3)
                        }
                    }
                    Meter(fraction, color: DS.accent)
                }
                VStack(alignment: .trailing, spacing: 1) {
                    Text(primary).font(.dsValue).foregroundStyle(DS.text).monospacedDigit().lineLimit(1)
                    if let secondary {
                        Text(secondary).font(.dsCaption).foregroundStyle(DS.text3).monospacedDigit().lineLimit(1)
                    }
                }
                .frame(width: 84, alignment: .trailing)
                Disclosure()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowHover()
    }
}

// MARK: - Health score

private struct ScoreDetail: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let chill = store.chill
        let status = Status.of(score: chill.score)
        let factors = store.chillFactors.sorted { $0.penalty > $1.penalty }
        VStack(alignment: .leading, spacing: 10) {
            Surface(glow: status.color) {
                HStack(spacing: DS.Space.l) {
                    Ring(value: Double(chill.score) / 100, color: status.color, lineWidth: 8) {
                        VStack(spacing: -3) {
                            Text("\(chill.score)").font(.dsDisplay).foregroundStyle(DS.text).monospacedDigit()
                            Text("of 100").font(.dsLabel).foregroundStyle(DS.text3)
                        }
                    }
                    .frame(width: 86, height: 86)
                    VStack(alignment: .leading, spacing: 5) {
                        Overline(text: chill.label, color: status.color)
                        Text(headline(chill.level)).font(.dsTitle).foregroundStyle(DS.text)
                        Text(summary(chill.score, factors))
                            .font(.dsBody)
                            .foregroundStyle(DS.text2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
            }

            Surface(padding: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    CardHeader(title: "What it looks at") {
                        Text("Points lost").font(.dsCaption).foregroundStyle(DS.text3)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                    ForEach(Array(factors.enumerated()), id: \.element.id) { index, factor in
                        if index > 0 { Hairline(inset: 56) }
                        FactorRow(factor: factor)
                    }
                }
                .padding(.bottom, 4)
            }

            DetailCard(title: "Scale") {
                VStack(spacing: 2) {
                    ScaleRow(label: "Chill", range: "85–100", meaning: "Plenty of headroom", color: DS.accent, current: chill.level == .chill)
                    ScaleRow(label: "Warm", range: "65–84", meaning: "Busy, but coping", color: DS.good, current: chill.level == .warm)
                    ScaleRow(label: "Toasty", range: "40–64", meaning: "Under strain", color: DS.warn, current: chill.level == .toasty)
                    ScaleRow(label: "On fire", range: "0–39", meaning: "Something is hogging the Mac", color: DS.bad, current: chill.level == .hot)
                }
            }

            Explainer(text: "Every Mac starts at 100. Points come off only for things you would feel: a busy CPU, work piling up, tight memory, swapping, a nearly full disk or heat. Click a row to see more.")
                .padding(.horizontal, 4)
        }
    }

    private func headline(_ level: ChillScore.Level) -> String {
        switch level {
        case .chill: "Plenty of headroom"
        case .warm: "Busy, but coping"
        case .toasty: "Under strain"
        case .hot: "Struggling"
        }
    }

    private func summary(_ score: Int, _ factors: [ChillFactor]) -> String {
        let lost = 100 - score
        guard lost > 0, let biggest = factors.first, biggest.penalty >= 0.5 else { return "Nothing is costing points right now." }
        return "Lost \(lost) point\(lost == 1 ? "" : "s"), mostly to \(biggest.phrase)."
    }
}

private struct FactorRow: View {
    let factor: ChillFactor
    @Environment(AppStore.self) private var store

    var body: some View {
        let lost = Int(factor.penalty.rounded())
        let status: Status = lost == 0 ? .good : (factor.penalty >= factor.maxPenalty * 0.5 ? .bad : .warn)
        Button {
            withAnimation(Nav.animation) { store.open(target) }
        } label: {
            HStack(spacing: DS.Space.m) {
                IconTile(symbol: factor.symbol, color: lost == 0 ? DS.text3 : status.color, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(factor.title).font(.dsBodyMedium).foregroundStyle(DS.text)
                    Text(factor.value).font(.dsCaption).foregroundStyle(DS.text2)
                }
                Spacer(minLength: 8)
                Text(lost == 0 ? "None" : "−\(lost)")
                    .font(.dsValue)
                    .foregroundStyle(lost == 0 ? DS.text3 : status.color)
                    .monospacedDigit()
                Disclosure()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowHover()
        .padding(.horizontal, 4)
    }

    private var target: Detail {
        switch factor.kind {
        case .cpu, .queue: .cpu
        case .memory, .swap: .memory
        case .disk: .disk
        case .heat: .power
        }
    }
}

private struct ScaleRow: View {
    let label: String
    let range: String
    let meaning: String
    let color: Color
    let current: Bool

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
                .font(current ? .dsBodyMedium : .dsBody)
                .foregroundStyle(current ? DS.text : DS.text2)
                .frame(width: 56, alignment: .leading)
            Text(meaning).font(.dsCaption).foregroundStyle(DS.text3).lineLimit(1)
            Spacer(minLength: 6)
            Text(range).font(.dsCaption.weight(.medium)).foregroundStyle(DS.text2).monospacedDigit()
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(current ? color.opacity(0.12) : Color.clear,
                    in: RoundedRectangle(cornerRadius: DS.Radius.tile, style: .continuous))
    }
}

// MARK: - CPU and GPU

private struct CPUDetail: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let cpu = store.cpu
        let status = Status.of(cpu.total)
        VStack(alignment: .leading, spacing: 10) {
            DetailCard(title: "Usage") {
                HStack(alignment: .top) {
                    StatBlock(label: "Total", value: Fmt.percent(cpu.total), color: status.valueColor)
                    StatBlock(label: "Apps", value: Fmt.percent(cpu.user), caption: "user")
                    StatBlock(label: "macOS", value: Fmt.percent(cpu.system), caption: "system")
                }
                Chart(series: [ChartSeries(values: store.cpuHistory, color: status.dataColor())], top: 1, scale: "100%")
            }

            if !cpu.perCore.isEmpty {
                DetailCard(title: "Cores", note: "\(cpu.perCore.count) cores") {
                    CoreBars(values: cpu.perCore)
                }
            }

            LoadCard()

            TopAppsCard(title: "Busiest apps",
                        apps: Array(store.apps.sorted { $0.cpu > $1.cpu }.prefix(6)),
                        measure: { $0.cpu },
                        primary: { Fmt.cpu($0.cpu) },
                        secondary: { Fmt.memory($0.memory) },
                        allSort: .cpu,
                        footnote: "100% means one full core, like Activity Monitor.")

            GPUCard()
        }
    }
}

private struct CoreBars: View {
    let values: [Double]

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(values.indices, id: \.self) { index in
                CoreBar(value: values[index], label: "\(index + 1)")
            }
        }
    }
}

private struct CoreBar: View {
    let value: Double
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(DS.track)
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Status.of(value).dataColor())
                    .frame(height: max(2, 44 * min(max(value, 0), 1)))
            }
            .frame(height: 44)
            Text(label).font(.system(size: 8.5)).foregroundStyle(DS.text3).monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .help("Core \(label): \(Fmt.percent(value))")
    }
}

private struct LoadCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let cpu = store.cpu
        let cores = max(store.coreCount, 1)
        let ratio = cpu.load1 / Double(cores)
        let status = Status.of(ratio / 4, warn: 0.5, bad: 1)
        let peak = max(store.loadHistory.max() ?? 0, Double(cores)) * 1.15
        DetailCard(title: "Waiting work", note: "load average") {
            HStack(alignment: .top) {
                StatBlock(label: "1 min", value: String(format: "%.1f", cpu.load1), color: status.valueColor)
                StatBlock(label: "5 min", value: String(format: "%.1f", cpu.load5))
                StatBlock(label: "15 min", value: String(format: "%.1f", cpu.load15))
            }
            Chart(series: [ChartSeries(values: store.loadHistory, color: status.dataColor())], top: peak,
                  scale: String(format: "%.0f", peak))
            Explainer(text: explanation(load: cpu.load1, cores: cores, ratio: ratio))
        }
    }

    private func explanation(load: Double, cores: Int, ratio: Double) -> String {
        let loadText = String(format: "%.1f", load)
        let perCore = String(format: "%.1f", ratio)
        if ratio < 1 {
            return "Load counts the tasks running or waiting to run. \(loadText) on \(cores) cores means every task gets a core right away."
        }
        if ratio < 2 {
            return "\(loadText) tasks want \(cores) cores, so some wait their turn. That's normal when the Mac is busy."
        }
        if ratio < 4 {
            return "Work is queuing: about \(perCore) tasks per core. Apps can feel slower until it clears."
        }
        return "Heavily overloaded: about \(perCore) tasks per core. This is what makes the pointer, typing and scrolling stutter."
    }
}

private struct GPUCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let users = store.apps
            .filter { (store.appGPU[$0.id] ?? 0) >= 0.001 }
            .sorted { (store.appGPU[$0.id] ?? 0) > (store.appGPU[$1.id] ?? 0) }
        VStack(alignment: .leading, spacing: 10) {
            DetailCard(title: "GPU", note: store.gpu.map { "\(Fmt.percent($0)) busy" } ?? "Not available") {
                Chart(series: [ChartSeries(values: store.gpuHistory, color: DS.violet)], top: 1, scale: "100%")
            }
            TopAppsCard(title: "Using the GPU",
                        apps: Array(users.prefix(5)),
                        measure: { store.appGPU[$0.id] ?? 0 },
                        primary: { Fmt.percent(store.appGPU[$0.id] ?? 0) },
                        secondary: { "\(Fmt.cpu($0.cpu)) CPU" },
                        empty: store.gpuMeasured ? "No app is using the GPU right now." : "Measuring which apps use the GPU…",
                        allSort: .gpu,
                        footnote: "Share of the GPU's time over the last few seconds. WindowServer draws everything on screen, so it always uses some.")
        }
    }
}

// MARK: - Memory

private struct MemoryDetail: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let m = store.memory
        let total = Double(max(m.total, 1))
        let status = Status.of(m.pressure)
        VStack(alignment: .leading, spacing: 10) {
            Surface(glow: status == .good ? nil : status.color) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Overline(text: "In use")
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(Fmt.memory(m.used)).font(.dsDisplay).foregroundStyle(DS.text).monospacedDigit()
                                Text("of \(Fmt.memory(m.total))").font(.dsBody).foregroundStyle(DS.text3)
                            }
                        }
                        Spacer()
                        Pill(text: "Pressure: \(m.pressure.plainLabel)", color: status.color, dot: true)
                    }
                    Meter(segments: [(Double(m.app) / total, DS.accent),
                                     (Double(m.wired) / total, DS.violet),
                                     (Double(m.compressed) / total, DS.neutral),
                                     (Double(m.cached) / total, DS.accent.opacity(0.3))], height: 10)
                    VStack(spacing: 0) {
                        SwatchRow(color: DS.accent, label: "App memory", value: Fmt.memory(m.app), note: "Used by the apps you run")
                        SwatchRow(color: DS.violet, label: "Wired", value: Fmt.memory(m.wired), note: "Reserved by macOS itself")
                        SwatchRow(color: DS.neutral, label: "Compressed", value: Fmt.memory(m.compressed), note: "Squeezed to fit more in")
                        SwatchRow(color: DS.accent.opacity(0.3), label: "Cached files", value: Fmt.memory(m.cached), note: "Borrowed for speed, freed instantly")
                        SwatchRow(color: DS.track, label: "Free", value: Fmt.memory(m.free))
                    }
                }
            }

            DetailCard(title: "History", note: "share in use") {
                Chart(series: [ChartSeries(values: store.memoryHistory, color: status.dataColor())], top: 1, scale: "100%")
            }

            DetailCard(title: "Swap") {
                InfoList(items: [
                    InfoItem(label: "Used", value: m.swapUsed > 0 ? Fmt.memory(m.swapUsed) : "None",
                             note: "Memory written out to disk when RAM runs short.",
                             status: Status.of(Double(m.swapUsed) / 4e9, warn: 0.25, bad: 0.75)),
                ])
                Explainer(text: m.swapUsed > 2_000_000_000
                          ? "Several gigabytes of swap slow things down. Quitting the biggest apps below frees it up."
                          : "A little swap is normal. It only matters when it grows into gigabytes.")
            }

            TopAppsCard(title: "Using the most memory",
                        apps: Array(store.apps.sorted { $0.memory > $1.memory }.prefix(6)),
                        measure: { Double($0.memory) },
                        primary: { Fmt.memory($0.memory) },
                        secondary: { "\(Fmt.cpu($0.cpu)) CPU" },
                        allSort: .memory)

            Explainer(text: "macOS keeps memory busy on purpose, so a nearly full bar is normal. Pressure is what tells you whether you are actually short.")
                .padding(.horizontal, 4)
        }
    }
}

// MARK: - Disk

private struct DiskDetail: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let d = store.disk
        let status = Status.of(d.usedFraction, warn: 0.8, bad: 0.9)
        let peak = max(store.diskReadHistory.max() ?? 0, store.diskWriteHistory.max() ?? 0, 1_000_000) * 1.15
        let busy = store.apps
            .filter { $0.diskRead + $0.diskWrite >= 4096 }
            .sorted { $0.diskRead + $0.diskWrite > $1.diskRead + $1.diskWrite }
        VStack(alignment: .leading, spacing: 10) {
            Surface {
                VStack(alignment: .leading, spacing: 12) {
                    Overline(text: d.volumeName)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(Fmt.bytes(d.available)).font(.dsDisplay).foregroundStyle(status.valueColor).monospacedDigit()
                        Text("free of \(Fmt.bytes(d.total))").font(.dsBody).foregroundStyle(DS.text3)
                    }
                    Meter(d.usedFraction, color: status.dataColor(), height: 10)
                    HStack {
                        Text("\(Fmt.bytes(d.used)) used").font(.dsCaption).foregroundStyle(DS.text2)
                        Spacer()
                        Button("Open Storage") { store.tab = .storage }
                            .buttonStyle(.ds(.secondary))
                    }
                }
            }

            DetailCard(title: "Activity") {
                HStack(alignment: .top) {
                    StatBlock(label: "Reading", value: Fmt.rate(d.readRate))
                    StatBlock(label: "Writing", value: Fmt.rate(d.writeRate))
                }
                Chart(series: [ChartSeries(values: store.diskReadHistory, color: DS.accent),
                               ChartSeries(values: store.diskWriteHistory, color: DS.violet, filled: false)],
                      top: peak, scale: Fmt.rate(peak))
                HStack(spacing: 14) {
                    LegendDot(color: DS.accent, label: "Read")
                    LegendDot(color: DS.violet, label: "Write")
                }
            }

            TopAppsCard(title: "Reading and writing",
                        apps: Array(busy.prefix(6)),
                        measure: { $0.diskRead + $0.diskWrite },
                        primary: { "R \(Fmt.rate($0.diskRead))" },
                        secondary: { "W \(Fmt.rate($0.diskWrite))" },
                        empty: "None of your apps are reading or writing much right now.",
                        footnote: "macOS only reports this for apps running as you, not for system processes.")

            if let report = store.report {
                let reclaimable = report.reclaimables.reduce(Int64(0)) { $0 + $1.size }
                DetailCard(title: "Storage scan", note: "Scanned \(Fmt.ago(report.scannedAt))") {
                    InfoList(items: [
                        InfoItem(label: "Can be freed", value: Fmt.bytes(reclaimable)),
                        InfoItem(label: "Safe to clean in one click", value: Fmt.bytes(report.safeReclaimableBytes)),
                    ])
                    Button("Review in Storage") { store.tab = .storage }
                        .buttonStyle(.ds(.primary))
                }
            }
        }
    }
}

// MARK: - Network

private struct NetworkDetail: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let n = store.network
        let peak = max(store.downHistory.max() ?? 0, store.upHistory.max() ?? 0, 50_000) * 1.15
        let users = store.apps
            .filter { (store.appNetwork[$0.id]?.total ?? 0) > 0 }
            .sorted { (store.appNetwork[$0.id]?.total ?? 0) > (store.appNetwork[$1.id]?.total ?? 0) }
        VStack(alignment: .leading, spacing: 10) {
            DetailCard(title: "Right now") {
                HStack(alignment: .top) {
                    StatBlock(label: "Download", value: Fmt.rate(n.downRate))
                    StatBlock(label: "Upload", value: Fmt.rate(n.upRate))
                }
                Chart(series: [ChartSeries(values: store.downHistory, color: DS.accent),
                               ChartSeries(values: store.upHistory, color: DS.violet, filled: false)],
                      top: peak, scale: Fmt.rate(peak))
                HStack(spacing: 14) {
                    LegendDot(color: DS.accent, label: "Download")
                    LegendDot(color: DS.violet, label: "Upload")
                }
            }

            DetailCard(title: "Since startup") {
                InfoList(items: [
                    InfoItem(label: "Downloaded", value: Fmt.bytes(n.totalDown)),
                    InfoItem(label: "Uploaded", value: Fmt.bytes(n.totalUp)),
                ])
            }

            TopAppsCard(title: "Apps using the network",
                        apps: Array(users.prefix(6)),
                        measure: { store.appNetwork[$0.id]?.total ?? 0 },
                        primary: { "↓ \(Fmt.rate(store.appNetwork[$0.id]?.down ?? 0))" },
                        secondary: { "↑ \(Fmt.rate(store.appNetwork[$0.id]?.up ?? 0))" },
                        empty: store.networkMeasured ? "No app is using the network right now." : "Measuring which apps use the network… about 10 seconds.",
                        allSort: .network)
        }
    }
}

// MARK: - Battery and power

private struct PowerDetail: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let p = store.power
        let users = store.apps.filter(\.hasEnergy).sorted { $0.energyW > $1.energyW }
        VStack(alignment: .leading, spacing: 10) {
            if p.hasBattery {
                Surface {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(p.percent)%").font(.dsDisplay).foregroundStyle(DS.text).monospacedDigit()
                            Text(stateText(p)).font(.dsBody).foregroundStyle(DS.text2)
                        }
                        Meter(Double(p.percent) / 100, color: batteryColor(p), height: 10)
                        if let minutes = p.minutesRemaining {
                            Text(p.isCharging ? "Full in \(Fmt.minutes(minutes))" : "About \(Fmt.minutes(minutes)) left")
                                .font(.dsCaption)
                                .foregroundStyle(DS.text2)
                        }
                    }
                }
            }

            AwakeCard()

            DetailCard(title: "Details") {
                InfoList(items: items(p))
            }

            TopAppsCard(title: "Using the most energy",
                        apps: Array(users.prefix(6)),
                        measure: { $0.energyW },
                        primary: { Fmt.watts($0.energyW) },
                        secondary: { "\(Fmt.cpu($0.cpu)) CPU" },
                        allSort: .energy,
                        footnote: "Measured for apps running as you. macOS doesn't report energy for system processes.")
        }
    }

    private func stateText(_ p: PowerSnapshot) -> String {
        if p.isCharging { return "Charging" }
        if p.onAC { return "Plugged in" }
        return "On battery"
    }

    private func batteryColor(_ p: PowerSnapshot) -> Color {
        if p.isCharging { return DS.good }
        if !p.onAC, p.percent <= 10 { return DS.bad }
        if !p.onAC, p.percent <= 20 { return DS.warn }
        return DS.accent
    }

    private func items(_ p: PowerSnapshot) -> [InfoItem] {
        var result: [InfoItem] = []
        if let watts = p.systemWatts {
            result.append(InfoItem(label: "Power draw", value: Fmt.watts(watts), note: "The whole Mac, right now"))
        }
        if p.onAC, let adapter = p.adapterWatts {
            result.append(InfoItem(label: "Power adapter", value: "\(adapter) W"))
        }
        if let health = p.health {
            result.append(InfoItem(label: "Battery health", value: Fmt.percent(health), note: "Capacity compared with new",
                                   status: Status.of(1 - health, warn: 0.2, bad: 0.35)))
        }
        if let cycles = p.cycleCount {
            result.append(InfoItem(label: "Charge cycles", value: Fmt.count(cycles)))
        }
        if p.hasBattery {
            result.append(InfoItem(label: "Low Power Mode", value: p.lowPowerMode ? "On" : "Off"))
        }
        result.append(InfoItem(label: "Heat", value: p.thermal.plainLabel, note: heatNote(p.thermal), status: Status.of(p.thermal)))
        return result
    }

    private func heatNote(_ thermal: ProcessInfo.ThermalState) -> String {
        switch thermal {
        case .nominal: "No heat management in effect."
        case .fair: "Fans may spin up a little."
        case .serious: "macOS is slowing things down to cool off."
        case .critical: "Heavily throttled to protect the hardware."
        @unknown default: "Unknown thermal state."
        }
    }
}

// MARK: - One app

private struct AppDetail: View {
    let id: String
    @Environment(AppStore.self) private var store

    var body: some View {
        if let app = store.apps.first(where: { $0.id == id }) {
            AppDetailContent(app: app)
        } else {
            Surface {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Not running").font(.dsHeadline).foregroundStyle(DS.text)
                    Text("This app has quit, so there's nothing left to measure.").font(.dsBody).foregroundStyle(DS.text2)
                }
            }
        }
    }
}

private struct AppDetailContent: View {
    let app: AppUsage
    @Environment(AppStore.self) private var store

    var body: some View {
        let processes = store.processes
            .filter { $0.appID == app.id }
            .sorted { ($0.cpu, $0.memory) > ($1.cpu, $1.memory) }
        VStack(alignment: .leading, spacing: 10) {
            Surface {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        FileIcon(path: app.appPath, fallback: app.isSystem ? "gearshape.2" : "terminal", size: 40)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(app.name).font(.dsTitle).foregroundStyle(DS.text).lineLimit(1)
                                if app.isSystem { Pill(text: "SYSTEM", color: DS.text3) }
                            }
                            Text(processCountText).font(.dsCaption).foregroundStyle(DS.text2)
                            AppOrigin(app: app)
                        }
                    }
                    if let about = ProcessGlossary.explain(app.name) {
                        Explainer(text: about)
                    }
                    actions
                }
            }

            ExplainCard(app: app)

            Surface {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 14) {
                    GridRow {
                        StatBlock(label: "CPU", value: Fmt.cpu(app.cpu),
                                  color: Status.of(app.cpu / 300, warn: 0.5, bad: 1).valueColor)
                        StatBlock(label: "Memory", value: Fmt.memory(app.memory))
                        StatBlock(label: "GPU", value: gpuText)
                    }
                    GridRow {
                        StatBlock(label: "Energy", value: app.hasEnergy ? Fmt.watts(app.energyW) : "—",
                                  caption: app.hasEnergy ? nil : "not reported")
                        StatBlock(label: "Network", value: networkText, caption: networkCaption)
                        StatBlock(label: "Disk", value: app.ownPids.isEmpty ? "—" : Fmt.rate(app.diskRead + app.diskWrite),
                                  caption: app.ownPids.isEmpty ? "not reported" : "read + write")
                    }
                }
            }

            Surface(padding: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Processes").font(.dsHeadline).foregroundStyle(DS.text)
                        Spacer()
                        Overline(text: "CPU").frame(width: 56, alignment: .trailing)
                        Overline(text: "Memory").frame(width: 64, alignment: .trailing)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                    ForEach(Array(processes.prefix(12).enumerated()), id: \.element.id) { index, process in
                        if index > 0 { Hairline(inset: 14) }
                        ProcessLine(process: process, launcher: launcherName(process))
                    }
                    if processes.count > 12 {
                        Text("and \(processes.count - 12) more")
                            .font(.dsCaption)
                            .foregroundStyle(DS.text3)
                            .padding(.horizontal, 14)
                            .padding(.top, 6)
                    }
                }
                .padding(.bottom, 8)
            }

            LaunchedCard(app: app)
            if store.isDocker(app) { ContainersCard() }
            PortsCard(app: app)
            AppHistoryCard(app: app)
        }
    }

    /// For a standalone process, the app that started it when that's a different app.
    private func launcherName(_ process: ProcessUsage) -> String? {
        guard let responsible = process.responsiblePID, responsible != process.pid,
              let owner = store.pidToApp[responsible], owner != app.id,
              let launcher = store.apps.first(where: { $0.id == owner }), launcher.appPath != nil else { return nil }
        return launcher.name
    }

    @ViewBuilder private var actions: some View {
        let path = app.appPath ?? (app.executablePath.hasPrefix("/") ? app.executablePath : nil)
        HStack(spacing: 6) {
            if app.canQuit {
                Button("Quit") { store.confirmQuit(app.id) }.buttonStyle(.ds(.primary))
                Button("Force Quit") { store.confirmQuit(app.id, force: true) }.buttonStyle(.ds(.secondary))
            }
            if let path {
                Button("Show in Finder") { store.reveal(path) }.buttonStyle(.ds(.secondary))
            }
            if !app.canQuit {
                Text(app.isSystem ? "Part of macOS, so it can't be quit here." : "Can't be quit from here.")
                    .font(.dsCaption)
                    .foregroundStyle(DS.text3)
            }
        }
    }

    private var processCountText: String {
        app.processCount == 1 ? "1 process" : "\(app.processCount) processes"
    }

    private var gpuText: String {
        guard store.gpuMeasured else { return "—" }
        return Fmt.percent(store.appGPU[app.id] ?? 0)
    }

    private var networkText: String {
        guard store.networkMeasured else { return "—" }
        return Fmt.rate(store.appNetwork[app.id]?.total ?? 0)
    }

    private var networkCaption: String? {
        guard store.networkMeasured else { return "measuring" }
        let rate = store.appNetwork[app.id] ?? NetRate()
        return "↓ \(Fmt.rate(rate.down)) ↑ \(Fmt.rate(rate.up))"
    }
}

private struct ProcessLine: View {
    let process: ProcessUsage
    var launcher: String?
    private let expanded = State(initialValue: false)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.snappy(duration: 0.2)) { expanded.wrappedValue.toggle() }
            } label: {
                row.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Show command line")
            if expanded.wrappedValue {
                CommandLineText(pid: process.pid)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    private var caption: String {
        var parts = ["PID \(String(process.pid))", "up \(Fmt.duration(Date().timeIntervalSince(process.startedAt)))"]
        if let launcher { parts.append("from \(launcher)") }
        return parts.joined(separator: " · ")
    }

    private var row: some View {
        HStack(spacing: 8) {
            Image(systemName: "chevron.right")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(DS.text3)
                .rotationEffect(.degrees(expanded.wrappedValue ? 90 : 0))
                .frame(width: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(process.name).font(.dsBodyMedium).foregroundStyle(DS.text).lineLimit(1).truncationMode(.middle)
                Text(caption).font(.dsCaption).foregroundStyle(DS.text3).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(Fmt.cpu(process.cpu))
                .font(.dsValue)
                .foregroundStyle(Status.of(process.cpu / 300, warn: 0.5, bad: 1).valueColor)
                .monospacedDigit()
                .frame(width: 56, alignment: .trailing)
            Text(Fmt.memory(process.memory))
                .font(.dsCaption)
                .foregroundStyle(DS.text2)
                .monospacedDigit()
                .frame(width: 64, alignment: .trailing)
        }
    }
}

/// Plain-language notes for processes people often wonder about.
enum ProcessGlossary {
    private static let notes: [String: String] = [
        "WindowServer": "Draws everything on your screen. It works harder with more displays, animations and apps that redraw constantly.",
        "kernel_task": "The core of macOS. High CPU here often means macOS is deliberately slowing things down to cool the Mac.",
        "Spotlight (mds_stores)": "Spotlight indexing your files so search works. It gets busy after big file changes and settles on its own.",
        "Spotlight worker": "Spotlight reading files to index them. Busy after big file changes; it settles on its own.",
        "mds": "Spotlight's indexing service. Busy after big file changes; it settles on its own.",
        "backupd": "Time Machine backing up your Mac.",
        "photoanalysisd": "Photos analysing your library for people and objects, usually while the Mac is idle.",
        "cloudd": "iCloud syncing files and app data.",
        "bird": "iCloud Drive syncing files.",
        "softwareupdated": "Checking for or downloading macOS updates.",
        "node": "Node.js: usually a development server, build tool or an app built on JavaScript.",
        "Web pages (WebKit)": "Web pages from Safari and other apps. Each tab can run in its own process.",
        "launchd": "Starts and supervises every other process on the Mac.",
        "coreaudiod": "Handles all sound in and out of the Mac.",
        "Docker": "Docker's Linux virtual machine. Its CPU and memory belong to your running containers.",
        "Storage cleanup (deleted)": "macOS clearing purgeable space, such as caches, when the disk gets full.",
    ]

    static func explain(_ name: String) -> String? { notes[name] }
}
