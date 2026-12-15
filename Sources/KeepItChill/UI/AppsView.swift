import SwiftUI

struct AppsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        let rows = Array(store.sortedApps.prefix(30))
        let top = max(rows.map(value).max() ?? 1, 0.000_001)

        VStack(alignment: .leading, spacing: 10) {
            SummaryCard()

            Segmented(options: AppSort.allCases.map { SegmentOption(value: $0, label: $0.rawValue) },
                      selection: $store.appSort, height: 24)

            if store.appSort == .network, !store.networkMeasured {
                Surface {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Measuring which apps use the network… about 10 seconds.")
                            .font(.dsBody).foregroundStyle(DS.text2)
                    }
                }
            } else if rows.isEmpty {
                Surface {
                    Text(store.appSort == .network ? "No app is using the network right now." : "Gathering data…")
                        .font(.dsBody).foregroundStyle(DS.text2)
                }
            } else {
                Surface(padding: 4) {
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, app in
                            if index > 0 { Hairline(inset: 48) }
                            AppRow(app: app, sort: store.appSort, fraction: value(app) / top,
                                   net: store.appNetwork[app.id] ?? NetRate())
                        }
                    }
                }
            }

            Text(footnote(store.appSort))
                .font(.dsCaption)
                .foregroundStyle(DS.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    private func value(_ app: AppUsage) -> Double {
        switch store.appSort {
        case .cpu: app.cpu
        case .memory: Double(app.memory)
        case .energy: app.energyW
        case .network: store.appNetwork[app.id]?.total ?? 0
        }
    }

    private func footnote(_ sort: AppSort) -> String {
        switch sort {
        case .cpu: "Helpers are grouped under their app. 100% means one full core, like Activity Monitor. Hover a row to quit it, or right-click for more."
        case .memory: "Your apps show their real memory footprint; system processes show resident memory."
        case .energy: "Measured power for apps running as you. macOS doesn't expose this for system processes."
        case .network: "Averaged over the last few seconds while this window is open."
        }
    }
}

private struct SummaryCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let apps = store.apps
        let processes = apps.reduce(0) { $0 + $1.processCount }
        let openApps = apps.filter { $0.appPath != nil }.count
        let cpuStatus = Status.of(store.cpu.total)
        let memStatus = Status.of(store.memory.pressure)
        Surface(padding: 0) {
            HStack(spacing: 0) {
                stat(label: "Apps", value: "\(openApps)", detail: "\(Fmt.count(processes)) processes", color: DS.text)
                divider
                stat(label: "CPU", value: Fmt.percent(store.cpu.total), detail: "\(store.coreCount) cores", color: cpuStatus.valueColor)
                divider
                stat(label: "Memory", value: Fmt.memory(store.memory.used), detail: "of \(Fmt.memory(store.memory.total))", color: memStatus.valueColor)
            }
            .padding(.vertical, 12)
        }
    }

    private var divider: some View {
        Rectangle().fill(DS.line).frame(width: 1, height: 38)
    }

    private func stat(label: String, value: String, detail: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Overline(text: label)
            Text(value)
                .font(.dsMetric)
                .foregroundStyle(color)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(detail).font(.dsCaption).foregroundStyle(DS.text3).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
    }
}

private struct AppRow: View {
    let app: AppUsage
    let sort: AppSort
    let fraction: Double
    let net: NetRate
    @Environment(AppStore.self) private var store
    private let hovering = State(initialValue: false)

    var body: some View {
        HStack(spacing: 10) {
            FileIcon(path: app.appPath, fallback: app.isSystem ? "gearshape.2" : "terminal", size: 26)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text(app.name).font(.dsBodyMedium).foregroundStyle(DS.text).lineLimit(1)
                    if app.processCount > 1 {
                        Text("×\(app.processCount)").font(.dsCaption).foregroundStyle(DS.text3)
                    }
                    if app.isSystem { Pill(text: "SYSTEM", color: DS.text3) }
                }
                Meter(fraction, color: status.dataColor())
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 1) {
                Text(primary)
                    .font(.dsValue)
                    .foregroundStyle(status.valueColor)
                    .monospacedDigit()
                Text(secondary).font(.dsCaption).foregroundStyle(DS.text3).monospacedDigit()
            }
            .frame(width: 78, alignment: .trailing)
            ZStack {
                if hovering.wrappedValue, app.canQuit {
                    IconButton(symbol: "xmark", help: "Quit \(app.name)") { store.confirmQuit(app.id) }
                }
            }
            .frame(width: 26)
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .padding(.vertical, 7)
        .background(hovering.wrappedValue ? DS.raised.opacity(0.7) : Color.clear,
                    in: RoundedRectangle(cornerRadius: DS.Radius.tile, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering.wrappedValue = $0 }
        .contextMenu {
            if app.canQuit {
                Button("Quit \(app.name)") { store.confirmQuit(app.id) }
                Button("Force Quit \(app.name)") { store.confirmQuit(app.id, force: true) }
            }
            if let path = app.appPath ?? (app.executablePath.hasPrefix("/") ? app.executablePath : nil) {
                Button("Show in Finder") { store.reveal(path) }
            }
        }
    }

    /// Only CPU has a meaningful "too much" per app; other sorts stay in the accent colour.
    private var status: Status {
        sort == .cpu ? Status.of(app.cpu / 300, warn: 0.5, bad: 1.0) : .good
    }

    private var primary: String {
        switch sort {
        case .cpu: Fmt.cpu(app.cpu)
        case .memory: Fmt.memory(app.memory)
        case .energy: Fmt.watts(app.energyW)
        case .network: "↓ \(Fmt.rate(net.down))"
        }
    }

    private var secondary: String {
        switch sort {
        case .cpu: Fmt.memory(app.memory)
        case .memory: "\(Fmt.cpu(app.cpu)) CPU"
        case .energy: "\(Fmt.cpu(app.cpu)) CPU"
        case .network: "↑ \(Fmt.rate(net.up))"
        }
    }
}
