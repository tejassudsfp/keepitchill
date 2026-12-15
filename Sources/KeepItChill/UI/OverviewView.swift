import SwiftUI

struct OverviewView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let update = store.availableUpdate { UpdateBanner(update: update) }
            StatusCard()
            MetricsGrid()
            AttentionCard()
            TopProcessesCard()
            TodayCard()
            PowerCard()
            Text("\(store.machine.osVersion) · refreshes every \(Int(store.settings.refreshInterval)) s")
                .font(.dsCaption)
                .foregroundStyle(DS.text3)
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
        }
    }
}

// MARK: - Update

private struct UpdateBanner: View {
    let update: AvailableUpdate
    @Environment(AppStore.self) private var store

    var body: some View {
        Surface(padding: 10, glow: DS.accent) {
            HStack(spacing: 10) {
                IconTile(symbol: "arrow.down.circle", size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Version \(update.version) is available").font(.dsHeadline).foregroundStyle(DS.text)
                    Text("You have \(UpdateChecker.currentVersion)").font(.dsCaption).foregroundStyle(DS.text3)
                }
                Spacer()
                Button("Download") { NSWorkspace.shared.open(update.url) }.buttonStyle(.ds(.primary))
                IconButton(symbol: "xmark", help: "Hide") { store.availableUpdate = nil }
            }
        }
    }
}

// MARK: - Status

private struct StatusCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let chill = store.chill
        let status = Status.of(score: chill.score)
        let issues = store.visibleInsights.sorted { $0.severity.rawValue > $1.severity.rawValue }
        Button {
            withAnimation(Nav.animation) { store.open(.score) }
        } label: {
            card(chill: chill, status: status, issues: issues)
        }
        .buttonStyle(.card)
        .help("Why this score?")
    }

    private func card(chill: ChillScore, status: Status, issues: [Insight]) -> some View {
        Surface(glow: status.color) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: DS.Space.l) {
                    Ring(value: Double(chill.score) / 100, color: status.color, lineWidth: 8) {
                        VStack(spacing: -3) {
                            Text("\(chill.score)")
                                .font(.dsDisplay)
                                .foregroundStyle(DS.text)
                                .monospacedDigit()
                                .contentTransition(.numericText(value: Double(chill.score)))
                            Text("of 100").font(.dsLabel).foregroundStyle(DS.text3)
                        }
                    }
                    .frame(width: 86, height: 86)

                    VStack(alignment: .leading, spacing: 5) {
                        Overline(text: chill.label, color: status.color)
                        Text(headline(issues))
                            .font(.dsTitle)
                            .foregroundStyle(DS.text)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(cause)
                            .font(.dsBody)
                            .foregroundStyle(DS.text2)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }

                Hairline().padding(.vertical, DS.Space.m)

                HStack(spacing: 0) {
                    Fact(label: "Heat", value: thermalText, status: Status.of(store.power.thermal))
                    Fact(label: "Memory", value: pressureText, status: Status.of(store.memory.pressure))
                    Fact(label: "Uptime", value: uptime, status: uptimeStatus)
                }
            }
        }
        .overlay(alignment: .topTrailing) { Disclosure().padding(14) }
    }

    private func headline(_ issues: [Insight]) -> String {
        if let first = issues.first, first.severity != .info { return first.title }
        switch store.chill.level {
        case .chill: return "Running smooth"
        case .warm: return "Busy, but coping fine"
        case .toasty: return "Working hard"
        case .hot: return "Struggling"
        }
    }

    private var cause: String {
        let busiest = store.apps.sorted { $0.cpu > $1.cpu }.prefix(2).filter { $0.cpu >= 20 }
        if busiest.isEmpty { return "Nothing is hogging your Mac." }
        return "Busiest: " + busiest.map { "\($0.name) \(Fmt.cpu($0.cpu))" }.joined(separator: ", ")
    }

    private var thermalText: String {
        switch store.power.thermal {
        case .nominal: "Cool"
        case .fair: "Warm"
        case .serious: "Hot"
        case .critical: "Throttling"
        @unknown default: "Unknown"
        }
    }

    private var pressureText: String {
        switch store.memory.pressure {
        case .normal: "Normal"
        case .warning: "Tight"
        case .critical: "Critical"
        }
    }

    private var uptime: String {
        guard let boot = store.bootTime else { return "—" }
        return Fmt.duration(Date().timeIntervalSince(boot))
    }

    private var uptimeStatus: Status {
        guard let boot = store.bootTime else { return .good }
        return Date().timeIntervalSince(boot) > 14 * 86_400 ? .warn : .good
    }
}

private struct Fact: View {
    let label: String
    let value: String
    let status: Status

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Overline(text: label)
            HStack(spacing: 6) {
                Circle().fill(status.color).frame(width: 6, height: 6)
                Text(value).font(.dsBodyMedium).foregroundStyle(DS.text).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Metrics

private struct MetricsGrid: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let cpuStatus = Status.of(store.cpu.total)
        let m = store.memory
        let memStatus = Status.of(m.pressure)
        let d = store.disk
        let diskStatus = Status.of(d.usedFraction, warn: 0.8, bad: 0.9)
        let total = Double(max(m.total, 1))
        let netTop = max(store.downHistory.max() ?? 0, store.upHistory.max() ?? 0, 50_000) * 1.15

        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                MetricTile(detail: .cpu, symbol: "cpu", title: "CPU", value: Fmt.percent(store.cpu.total), unit: nil,
                           status: cpuStatus, caption: cpuCaption) {
                    Sparkline(values: store.cpuHistory, color: cpuStatus.dataColor(), maxValue: 1)
                }
                .help("User \(Fmt.percent(store.cpu.user)) · System \(Fmt.percent(store.cpu.system)) · \(store.machine.performanceCores)P + \(store.machine.efficiencyCores)E cores")

                MetricTile(detail: .memory, symbol: "memorychip", title: "Memory", value: Fmt.memory(m.used), unit: "of \(Fmt.memory(m.total))",
                           status: memStatus, caption: m.swapUsed > 0 ? "Swap \(Fmt.memory(m.swapUsed))" : "No swap") {
                    Meter(segments: [(Double(m.app) / total, memStatus.dataColor()),
                                     (Double(m.wired) / total, DS.violet),
                                     (Double(m.compressed) / total, DS.neutral)])
                }
                .help("App \(Fmt.memory(m.app)) · Wired \(Fmt.memory(m.wired)) · Compressed \(Fmt.memory(m.compressed))")
            }
            GridRow {
                MetricTile(detail: .disk, symbol: "internaldrive", title: "Disk", value: Fmt.bytes(d.available), unit: "free",
                           status: diskStatus, caption: "Read \(Fmt.rate(d.readRate)) · Write \(Fmt.rate(d.writeRate))") {
                    Meter(d.usedFraction, color: diskStatus.dataColor(), height: 6)
                }
                .help("\(d.volumeName): \(Fmt.bytes(d.used)) used of \(Fmt.bytes(d.total))")

                MetricTile(detail: .network, symbol: "arrow.down.circle", title: "Network", value: Fmt.rate(store.network.downRate), unit: "down",
                           status: .good, caption: "Up \(Fmt.rate(store.network.upRate))") {
                    ZStack {
                        Sparkline(values: store.downHistory, color: DS.accent, maxValue: netTop)
                        Sparkline(values: store.upHistory, color: DS.violet, maxValue: netTop, filled: false)
                    }
                }
                .help("Since boot: down \(Fmt.bytes(store.network.totalDown)) · up \(Fmt.bytes(store.network.totalUp))")
            }
        }
    }

    private var cpuCaption: String {
        let load = "Load \(Int(store.cpu.load1.rounded()))"
        guard let gpu = store.gpu else { return load }
        return "\(load) · GPU \(Fmt.percent(gpu))"
    }
}

private struct MetricTile<Visual: View>: View {
    let detail: Detail
    let symbol: String
    let title: String
    let value: String
    let unit: String?
    let status: Status
    let caption: String
    @ViewBuilder let visual: () -> Visual
    @Environment(AppStore.self) private var store

    var body: some View {
        Button {
            withAnimation(Nav.animation) { store.open(detail) }
        } label: {
            tile
        }
        .buttonStyle(.card)
    }

    private var tile: some View {
        Surface(padding: 12) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    Image(systemName: symbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(DS.text3)
                    Overline(text: title)
                    Spacer()
                    Circle().fill(status.color).frame(width: 6, height: 6)
                    Disclosure()
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value)
                        .font(.dsMetric)
                        .foregroundStyle(status.valueColor)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .contentTransition(.numericText())
                    if let unit {
                        Text(unit).font(.dsCaption).foregroundStyle(DS.text3).lineLimit(1)
                    }
                }
                visual()
                    .frame(height: 24)
                Text(caption)
                    .font(.dsCaption)
                    .foregroundStyle(DS.text2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
    }
}

// MARK: - Needs attention

private struct AttentionCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let insights = Array(store.visibleInsights.sorted { $0.severity.rawValue > $1.severity.rawValue }.prefix(5))
        if insights.isEmpty {
            Surface {
                HStack(spacing: DS.Space.m) {
                    IconTile(symbol: "checkmark", color: DS.good, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("All clear").font(.dsHeadline).foregroundStyle(DS.text)
                        Text("Nothing needs your attention right now.").font(.dsBody).foregroundStyle(DS.text2)
                    }
                }
            }
        } else {
            Surface(padding: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    CardHeader(title: "Needs attention") {
                        Pill(text: "\(insights.count)", color: Status.of(insights[0].severity).color)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                    ForEach(Array(insights.enumerated()), id: \.element.id) { index, insight in
                        if index > 0 { Hairline(inset: 56) }
                        InsightRow(insight: insight)
                    }
                }
                .padding(.bottom, 4)
            }
        }
    }
}

private struct InsightRow: View {
    let insight: Insight
    @Environment(AppStore.self) private var store
    private let hovering = State(initialValue: false)

    var body: some View {
        let status = Status.of(insight.severity)
        HStack(alignment: .top, spacing: DS.Space.m) {
            IconTile(symbol: insight.symbol, color: status == .good ? DS.accent : status.color, size: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(insight.title)
                    .font(.dsHeadline)
                    .foregroundStyle(DS.text)
                    .padding(.trailing, 20)
                Text(insight.detail)
                    .font(.dsBody)
                    .foregroundStyle(DS.text2)
                    .fixedSize(horizontal: false, vertical: true)
                if !insight.buttons.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(Array(insight.buttons.enumerated()), id: \.offset) { index, button in
                            Button(button.label) { store.perform(button.action) }
                                .buttonStyle(.ds(index == 0 ? .primary : .secondary))
                        }
                    }
                    .padding(.top, 5)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .overlay(alignment: .topTrailing) {
            if hovering.wrappedValue {
                IconButton(symbol: "xmark", help: "Hide for 6 hours") { store.snooze(insight) }
                    .padding(6)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering.wrappedValue = $0 }
    }
}

// MARK: - Top processes

private struct TopProcessesCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let top = Array(store.apps.sorted { $0.cpu > $1.cpu }.prefix(4))
        let peak = max(top.first?.cpu ?? 1, 100)
        if !top.isEmpty {
            Surface(padding: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    CardHeader(title: "Top processes") {
                        Button {
                            store.appSort = .cpu
                            store.tab = .apps
                        } label: {
                            HStack(spacing: 3) {
                                Text("All apps")
                                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                            }
                        }
                        .buttonStyle(.ds(.ghost))
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 2)
                    ForEach(top) { app in
                        ProcessRow(app: app, fraction: app.cpu / peak)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 6)
            }
        }
    }
}

private struct ProcessRow: View {
    let app: AppUsage
    let fraction: Double
    @Environment(AppStore.self) private var store

    var body: some View {
        Button {
            withAnimation(Nav.animation) { store.open(.app(app.id)) }
        } label: {
            row
        }
        .buttonStyle(.plain)
        .rowHover()
    }

    private var row: some View {
        let status = Status.of(app.cpu / 300, warn: 0.5, bad: 1.0)
        return HStack(spacing: 10) {
            FileIcon(path: app.appPath, fallback: app.isSystem ? "gearshape.2" : "terminal", size: 22)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Text(app.name).font(.dsBodyMedium).foregroundStyle(DS.text).lineLimit(1)
                    if app.processCount > 1 {
                        Text("×\(app.processCount)").font(.dsCaption).foregroundStyle(DS.text3)
                    }
                }
                Meter(fraction, color: status.dataColor())
            }
            Text(Fmt.cpu(app.cpu))
                .font(.dsValue)
                .foregroundStyle(status.valueColor)
                .monospacedDigit()
                .frame(width: 50, alignment: .trailing)
            Disclosure()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

// MARK: - Power

private struct PowerCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let p = store.power
        Button {
            withAnimation(Nav.animation) { store.open(.power) }
        } label: {
            card(p)
        }
        .buttonStyle(.card)
    }

    private func card(_ p: PowerSnapshot) -> some View {
        Surface {
            HStack(spacing: DS.Space.m) {
                IconTile(symbol: symbol(p), color: color(p), size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(primaryLine(p)).font(.dsHeadline).foregroundStyle(DS.text)
                    Text(secondaryLine(p)).font(.dsCaption).foregroundStyle(DS.text2).lineLimit(1)
                }
                Spacer(minLength: 4)
                if let health = p.health {
                    VStack(alignment: .trailing, spacing: 3) {
                        Overline(text: "Health")
                        Text(Fmt.percent(health))
                            .font(.dsValue)
                            .foregroundStyle(Status.of(1 - health, warn: 0.2, bad: 0.35).valueColor)
                    }
                }
                Disclosure()
            }
        }
    }

    private func symbol(_ p: PowerSnapshot) -> String {
        guard p.hasBattery else { return "powerplug" }
        if p.isCharging { return "bolt.fill" }
        switch p.percent {
        case 88...: return "battery.100percent"
        case 63..<88: return "battery.75percent"
        case 38..<63: return "battery.50percent"
        case 13..<38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    private func color(_ p: PowerSnapshot) -> Color {
        guard p.hasBattery else { return DS.text3 }
        if p.isCharging { return DS.good }
        if !p.onAC, p.percent <= 10 { return DS.bad }
        if !p.onAC, p.percent <= 20 { return DS.warn }
        return DS.accent
    }

    private func primaryLine(_ p: PowerSnapshot) -> String {
        guard p.hasBattery else { return "Power adapter" }
        if p.isCharging { return "\(p.percent)% · Charging" }
        if p.onAC { return "\(p.percent)% · Plugged in" }
        return p.lowPowerMode ? "\(p.percent)% · Low Power Mode" : "\(p.percent)% · On battery"
    }

    private func secondaryLine(_ p: PowerSnapshot) -> String {
        var parts: [String] = []
        if let minutes = p.minutesRemaining { parts.append(p.isCharging ? "Full in \(Fmt.minutes(minutes))" : "\(Fmt.minutes(minutes)) left") }
        if let watts = p.systemWatts { parts.append("Drawing \(Fmt.watts(watts))") }
        if let cycles = p.cycleCount { parts.append("\(cycles) cycles") }
        if parts.isEmpty, p.onAC, let adapter = p.adapterWatts { parts.append("\(adapter) W adapter") }
        return parts.isEmpty ? "Energy" : parts.joined(separator: " · ")
    }
}
