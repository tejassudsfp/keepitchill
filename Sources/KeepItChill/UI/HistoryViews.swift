import SwiftUI

// MARK: - History page

struct HistoryDetail: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        let summary = store.historySummary(store.historyRange)
        VStack(alignment: .leading, spacing: 10) {
            Segmented(options: HistoryRange.allCases.map { SegmentOption(value: $0, label: $0.rawValue) },
                      selection: $store.historyRange, height: 26)
                .onChange(of: store.historyRange) { _, range in
                    if range == .week { store.loadWeek() }
                }

            if !store.settings.recordHistory {
                EmptyHistory(text: "History is off. Turn it on in Settings to see how your Mac does over time.")
            } else if summary.recordedMinutes < 2 {
                EmptyHistory(text: "Keep It Chill saves a summary every minute. Come back in a little while to see how things are going.")
            } else {
                HistorySummaryCard(summary: summary)
                if store.aiReady, summary.recordedMinutes >= 10 {
                    AISummaryCard(summary: summary)
                }
                TimelineCard(title: "Health score", values: summary.score, top: 100, color: DS.good,
                             range: summary.range, scale: "100", status: { Status.of(score: Int($0)).color })
                TimelineCard(title: "CPU", values: summary.cpu, top: 1, color: DS.accent, range: summary.range, scale: "100%")
                TimelineCard(title: "Memory in use", values: summary.memory, top: 1, color: DS.violet, range: summary.range, scale: "100%")
                if summary.gpu.filled.contains(where: { $0 > 0.01 }) {
                    TimelineCard(title: "GPU", values: summary.gpu, top: 1, color: DS.warn, range: summary.range, scale: "100%")
                }
                MomentsCard(moments: summary.moments, range: summary.range)
                HogsCard(title: "Most CPU time", hogs: Array(summary.hogs.prefix(6)),
                         value: { coreTime($0.coreMinutes) }, caption: { "\(Fmt.cpu($0.averageCPU)) on average" },
                         measure: \.coreMinutes,
                         footnote: "CPU time adds up every core it used: one core kept fully busy for an hour is 1 h.")
                if !summary.gpuHogs.isEmpty {
                    HogsCard(title: "Most GPU time", hogs: Array(summary.gpuHogs.prefix(4)),
                             value: { Fmt.duration($0.gpuMinutes * 60) }, caption: { _ in "busy GPU time" },
                             measure: \.gpuMinutes)
                }
                HogsCard(title: "Most memory", hogs: Array(summary.memoryHogs.prefix(4)),
                         value: { Fmt.memory(UInt64($0.peakMemoryMB * 1e6)) }, caption: { _ in "at its peak" },
                         measure: \.peakMemoryMB)
                Text("Saved on this Mac for \(HistoryStore.keepDays) days, then deleted. Gaps are times your Mac was asleep or Keep It Chill wasn't running.")
                    .font(.dsCaption)
                    .foregroundStyle(DS.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
        .onAppear { if store.historyRange == .week { store.loadWeek() } }
    }

    private func coreTime(_ coreMinutes: Double) -> String {
        coreMinutes < 1 ? "<1 min" : Fmt.duration(coreMinutes * 60)
    }
}

private struct EmptyHistory: View {
    let text: String

    var body: some View {
        Surface {
            HStack(alignment: .top, spacing: 12) {
                IconTile(symbol: "clock.arrow.circlepath", size: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text("No history yet").font(.dsHeadline).foregroundStyle(DS.text)
                    Text(text).font(.dsBody).foregroundStyle(DS.text2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct HistorySummaryCard: View {
    let summary: HistorySummary

    var body: some View {
        Surface {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    StatBlock(label: "Average score", value: summary.averageScore.map { "\(Int($0.rounded()))" } ?? "—",
                              color: summary.averageScore.map { Status.of(score: Int($0)).valueColor } ?? DS.text)
                    StatBlock(label: "Lowest", value: summary.lowestScore.map(String.init) ?? "—",
                              caption: summary.lowestAt.map { when($0) },
                              color: summary.lowestScore.map { Status.of(score: $0).valueColor } ?? DS.text)
                    StatBlock(label: "Recorded", value: Fmt.duration(Double(summary.recordedMinutes) * 60),
                              caption: summary.moments.isEmpty ? "no rough patches" : "\(summary.moments.count) rough patch\(summary.moments.count == 1 ? "" : "es")")
                }
            }
        }
    }

    private func when(_ date: Date) -> String {
        summary.range == .week ? date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
                               : date.formatted(date: .omitted, time: .shortened)
    }
}

/// Bars over time. A missing bar means nothing was recorded then.
struct TimelineCard: View {
    let title: String
    let values: [Double?]
    let top: Double
    let color: Color
    let range: HistoryRange
    var scale: String?
    var status: ((Double) -> Color)?

    var body: some View {
        let latest = values.last { $0 != nil } ?? nil
        DetailCard(title: title, note: average.map { "Average \(format($0))" }) {
            VStack(alignment: .leading, spacing: 4) {
                ZStack(alignment: .top) {
                    VStack(spacing: 0) {
                        Hairline()
                        Spacer(minLength: 0)
                        Hairline()
                        Spacer(minLength: 0)
                        Hairline()
                    }
                    Canvas { context, size in
                        let count = max(values.count, 1)
                        let slot = size.width / CGFloat(count)
                        let gap = min(2, slot * 0.25)
                        for (index, value) in values.enumerated() {
                            guard let value else { continue }
                            let height = max(1.5, CGFloat(min(value / top, 1)) * size.height)
                            let rect = CGRect(x: CGFloat(index) * slot + gap / 2, y: size.height - height,
                                              width: max(slot - gap, 1), height: height)
                            let fill = status?(value) ?? color
                            context.fill(Path(roundedRect: rect, cornerRadius: min(1.5, rect.width / 2)), with: .color(fill.opacity(0.85)))
                        }
                    }
                }
                .frame(height: 54)
                HStack {
                    Text(range == .day ? "24 h ago" : "7 days ago")
                    Spacer()
                    if let scale { Text("Top: \(scale)"); Spacer() }
                    Text(latest == nil ? "Now" : "Now")
                }
                .font(.system(size: 9.5))
                .foregroundStyle(DS.text3)
            }
        }
    }

    private var average: Double? {
        let filled = values.filled
        return filled.isEmpty ? nil : filled.reduce(0, +) / Double(filled.count)
    }

    private func format(_ value: Double) -> String {
        top == 1 ? Fmt.percent(value) : "\(Int(value.rounded()))"
    }
}

private struct MomentsCard: View {
    let moments: [Moment]
    let range: HistoryRange

    var body: some View {
        Surface(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                CardHeader(title: "Rough patches")
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 6)
                if moments.isEmpty {
                    Text("None. Your Mac stayed comfortable the whole time.")
                        .font(.dsBody)
                        .foregroundStyle(DS.text2)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 12)
                } else {
                    ForEach(Array(moments.prefix(8).enumerated()), id: \.element.id) { index, moment in
                        if index > 0 { Hairline(inset: 14) }
                        MomentRow(moment: moment, range: range)
                    }
                    .padding(.bottom, 6)
                }
            }
        }
    }
}

private struct MomentRow: View {
    let moment: Moment
    let range: HistoryRange

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: moment.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(moment.kind == .hot || moment.kind == .struggling ? DS.bad : DS.warn)
                .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(moment.title).font(.dsBodyMedium).foregroundStyle(DS.text)
                    Spacer(minLength: 8)
                    Text(when).font(.dsCaption).foregroundStyle(DS.text3).monospacedDigit()
                }
                Text(detail).font(.dsCaption).foregroundStyle(DS.text2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }

    private var when: String {
        let start = range == .week ? moment.start.formatted(.dateTime.weekday(.abbreviated).hour().minute())
                                   : moment.start.formatted(date: .omitted, time: .shortened)
        return "\(start) · \(Fmt.duration(moment.end.timeIntervalSince(moment.start)))"
    }

    private var detail: String {
        var parts = [moment.peak]
        for kind in moment.also {
            switch kind {
            case .overloaded: parts.append("overloaded")
            case .hot: parts.append("running hot")
            case .memory: parts.append("memory tight")
            case .swap: parts.append("heavy swapping")
            case .struggling: parts.append("score down to \(moment.lowestScore)")
            }
        }
        var text = parts.joined(separator: ", ")
        text = text.prefix(1).uppercased() + text.dropFirst()
        if let culprit = moment.culprit { text += ". Busiest: \(culprit)" }
        return text + "."
    }
}

private struct HogsCard: View {
    let title: String
    let hogs: [AppHog]
    let value: (AppHog) -> String
    let caption: (AppHog) -> String
    let measure: KeyPath<AppHog, Double>
    var footnote: String?
    @Environment(AppStore.self) private var store

    var body: some View {
        let top = max(hogs.map { $0[keyPath: measure] }.max() ?? 0, 0.000_1)
        Surface(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                CardHeader(title: title)
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                if hogs.isEmpty {
                    Text("Nothing stood out.")
                        .font(.dsBody)
                        .foregroundStyle(DS.text2)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                }
                ForEach(hogs) { hog in
                    HogRow(hog: hog, fraction: hog[keyPath: measure] / top, value: value(hog), caption: caption(hog),
                           app: store.apps.first { $0.id == hog.id })
                }
                if let footnote {
                    Text(footnote)
                        .font(.dsCaption)
                        .foregroundStyle(DS.text3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.top, 4)
                }
            }
            .padding(.bottom, 10)
        }
    }
}

private struct HogRow: View {
    let hog: AppHog
    let fraction: Double
    let value: String
    let caption: String
    let app: AppUsage?
    @Environment(AppStore.self) private var store

    var body: some View {
        Button {
            withAnimation(Nav.animation) { store.open(.app(hog.id)) }
        } label: {
            HStack(spacing: 10) {
                FileIcon(path: app?.appPath ?? (hog.id.hasSuffix(".app") ? hog.id : nil),
                         fallback: app?.isSystem == true ? "gearshape.2" : "terminal", size: 22)
                VStack(alignment: .leading, spacing: 5) {
                    Text(hog.name).font(.dsBodyMedium).foregroundStyle(DS.text).lineLimit(1)
                    Meter(fraction, color: DS.accent)
                }
                VStack(alignment: .trailing, spacing: 1) {
                    Text(value).font(.dsValue).foregroundStyle(DS.text).monospacedDigit().lineLimit(1)
                    Text(caption).font(.dsCaption).foregroundStyle(DS.text3).monospacedDigit().lineLimit(1)
                }
                .frame(width: 96, alignment: .trailing)
                Disclosure().opacity(app == nil ? 0 : 1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(app == nil)
        .rowHover()
        .padding(.horizontal, 4)
    }
}

// MARK: - Overview card

/// A glance at the last 24 hours on the Overview; opens the History page.
struct TodayCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let summary = store.historySummary(.day)
        if store.settings.recordHistory, summary.recordedMinutes >= 5 {
            Button {
                withAnimation(Nav.animation) { store.open(.history) }
            } label: {
                Surface {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Last 24 hours").font(.dsHeadline).foregroundStyle(DS.text)
                            Spacer()
                            Text(line(summary)).font(.dsCaption).foregroundStyle(DS.text3).lineLimit(1)
                            Disclosure()
                        }
                        MiniTimeline(values: summary.score)
                        if let text = headline(summary) {
                            Text(text)
                                .font(.dsCaption)
                                .foregroundStyle(DS.text2)
                                .lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .buttonStyle(.card)
            .help("See history")
        }
    }

    private func line(_ summary: HistorySummary) -> String {
        guard let average = summary.averageScore else { return "" }
        return "average \(Int(average.rounded()))"
    }

    private func headline(_ summary: HistorySummary) -> String? {
        if let ai = store.summaries[HistoryRange.day.rawValue], ai.done, !ai.failed, !ai.text.isEmpty { return ai.text }
        var parts: [String] = []
        if let busiest = summary.hogs.first { parts.append("Busiest: \(busiest.name)") }
        parts.append(summary.moments.isEmpty ? "no rough patches" : "\(summary.moments.count) rough patch\(summary.moments.count == 1 ? "" : "es")")
        return parts.joined(separator: " · ")
    }
}

/// Score bars coloured by how healthy each half hour was.
private struct MiniTimeline: View {
    let values: [Double?]

    var body: some View {
        Canvas { context, size in
            let slot = size.width / CGFloat(max(values.count, 1))
            for (index, value) in values.enumerated() {
                let rect = CGRect(x: CGFloat(index) * slot + 0.75, y: 0, width: max(slot - 1.5, 1), height: size.height)
                let color = value.map { Status.of(score: Int($0)).color.opacity(0.8) } ?? DS.track
                context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(color))
            }
        }
        .frame(height: 14)
    }
}

// MARK: - Apple Intelligence

struct AIBadge: View {
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "apple.intelligence").font(.system(size: 10, weight: .semibold))
            Text("Apple Intelligence · can make mistakes").font(.system(size: 10))
        }
        .foregroundStyle(DS.text3)
    }
}

/// Streams in text, with a placeholder while the model starts.
struct AIBody: View {
    let text: AIText?

    var body: some View {
        if let text, !text.text.isEmpty {
            Text(text.text)
                .font(.dsBody)
                .foregroundStyle(text.failed ? DS.text2 : DS.text)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        } else {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Thinking on device…").font(.dsCaption).foregroundStyle(DS.text3)
            }
        }
    }
}

private struct AISummaryCard: View {
    let summary: HistorySummary
    @Environment(AppStore.self) private var store

    var body: some View {
        let text = store.summaries[summary.range.rawValue]
        Surface(glow: DS.violet) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("In short").font(.dsHeadline).foregroundStyle(DS.text)
                    Spacer()
                    AIBadge()
                }
                AIBody(text: text)
            }
        }
        .onAppear { store.summarize(summary) }
        .onChange(of: summary.range) { store.summarize(summary) }
    }
}
