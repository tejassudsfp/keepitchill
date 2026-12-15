import SwiftUI

struct StorageView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DiskCard()

            if let progress = store.scanProgress {
                ScanProgressCard(progress: progress)
            } else if store.report == nil {
                ScanPromptCard()
            }

            if let report = store.report {
                ReclaimCard(report: report)
                QuickWinsCard(report: report)
                BigFilesCard(report: report)
                FoldersCard(report: report)
                AppSizesCard(report: report)
            }

            HStack {
                Button {
                    store.confirmEmptyTrash()
                } label: {
                    Label("Empty Trash", systemImage: "trash")
                }
                .buttonStyle(.ds(.secondary))
                Spacer()
                if let report = store.report {
                    Text("\(Fmt.count(report.fileCount)) files checked in \(Int(report.duration.rounded())) s")
                        .font(.dsCaption)
                        .foregroundStyle(DS.text3)
                }
            }
            .padding(.top, 2)
        }
    }
}

// MARK: - Disk

private struct DiskCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let d = store.disk
        let total = Double(max(d.total, 1))
        let status = Status.of(d.usedFraction, warn: 0.8, bad: 0.9)
        let parts = parts(d)
        Surface {
            VStack(alignment: .leading, spacing: DS.Space.m) {
                HStack(spacing: DS.Space.s) {
                    Overline(text: d.volumeName)
                    Spacer()
                    if let report = store.report, !store.isScanning {
                        Text("Scanned \(Fmt.ago(report.scannedAt))").font(.dsCaption).foregroundStyle(DS.text3)
                        Button {
                            store.startScan(manual: true)
                        } label: {
                            Label("Rescan", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.ds(.secondary))
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Fmt.bytes(d.available))
                        .font(.dsDisplay)
                        .foregroundStyle(status.valueColor)
                        .monospacedDigit()
                        .lineLimit(1)
                    Text("free of \(Fmt.bytes(d.total))").font(.dsBody).foregroundStyle(DS.text2).lineLimit(1)
                }

                Meter(segments: parts.map { (Double($0.bytes) / total, $0.color) }, height: 10)

                HStack(alignment: .top, spacing: 0) {
                    ForEach(parts, id: \.label) { part in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                RoundedRectangle(cornerRadius: 2).fill(part.color).frame(width: 8, height: 8)
                                Text(part.label).font(.dsCaption).foregroundStyle(DS.text2).lineLimit(1)
                            }
                            Text(Fmt.bytes(part.bytes))
                                .font(.dsValue)
                                .foregroundStyle(DS.text)
                                .monospacedDigit()
                                .padding(.leading, 13)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private struct Part {
        let label: String
        let bytes: Int64
        let color: Color
    }

    private func parts(_ d: DiskSnapshot) -> [Part] {
        guard let report = store.report else {
            return [Part(label: "Used", bytes: d.used, color: DS.accent)]
        }
        let home = min(report.homeBytes, d.used)
        let apps = min(report.appsBytes, max(0, d.used - home))
        let other = max(0, d.used - home - apps)
        return [
            Part(label: "Your files", bytes: home, color: DS.accent),
            Part(label: "Apps", bytes: apps, color: DS.violet),
            Part(label: "System", bytes: other, color: DS.neutral),
        ]
    }
}

// MARK: - Scan states

private struct ScanPromptCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        Surface {
            HStack(alignment: .top, spacing: DS.Space.m) {
                IconTile(symbol: "magnifyingglass", size: 32)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Find what's eating your disk").font(.dsHeadline).foregroundStyle(DS.text)
                    Text("Looks through your home folder for big files, caches, old installers and build leftovers. macOS may ask once for folder access. Nothing leaves your Mac.")
                        .font(.dsBody)
                        .foregroundStyle(DS.text2)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Scan now") { store.startScan(manual: true) }
                        .buttonStyle(.ds(.primary))
                        .padding(.top, 4)
                }
            }
        }
    }
}

private struct ScanProgressCard: View {
    let progress: ScanProgress
    @Environment(AppStore.self) private var store

    var body: some View {
        Surface {
            HStack(spacing: DS.Space.m) {
                ProgressView().controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Scanning · \(Fmt.count(progress.files)) files · \(Fmt.bytes(progress.bytes))")
                        .font(.dsHeadline)
                        .foregroundStyle(DS.text)
                        .monospacedDigit()
                    Text(progress.location.isEmpty ? "Starting…" : progress.location)
                        .font(.dsCaption)
                        .foregroundStyle(DS.text3)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Button("Stop") { store.cancelScan() }
                    .buttonStyle(.ds(.secondary))
            }
        }
    }
}

// MARK: - Reclaimable

private struct ReclaimCard: View {
    let report: StorageReport

    var body: some View {
        let total = report.reclaimables.reduce(Int64(0)) { $0 + $1.size }
        if total > 0 {
            Surface(glow: DS.good) {
                HStack(spacing: DS.Space.m) {
                    IconTile(symbol: "sparkles", color: DS.good, size: 36)
                    VStack(alignment: .leading, spacing: 3) {
                        Overline(text: "Can be freed", color: DS.good)
                        Text(Fmt.bytes(total))
                            .font(.dsMetric)
                            .foregroundStyle(DS.text)
                            .monospacedDigit()
                        Text(report.safeReclaimableBytes > 0
                             ? "\(Fmt.bytes(report.safeReclaimableBytes)) of it is safe to clean in one click."
                             : "Review the suggestions below.")
                            .font(.dsBody)
                            .foregroundStyle(DS.text2)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

// MARK: - Quick wins

private struct QuickWinsCard: View {
    let report: StorageReport

    var body: some View {
        let items = report.reclaimables
        if !items.isEmpty {
            Surface(padding: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    CardHeader(title: "Quick wins") {
                        Text("\(items.count) suggestions").font(.dsCaption).foregroundStyle(DS.text3)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Hairline(inset: 56) }
                        QuickWinRow(item: item)
                    }
                }
                .padding(.bottom, 4)
            }
        }
    }
}

private struct QuickWinRow: View {
    let item: Reclaimable
    @Environment(AppStore.self) private var store

    var body: some View {
        HStack(alignment: .center, spacing: DS.Space.m) {
            IconTile(symbol: item.symbol, color: item.safe ? DS.good : DS.accent, size: 30)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.title).font(.dsHeadline).foregroundStyle(DS.text).lineLimit(1)
                    if item.safe { Pill(text: "SAFE", color: DS.good) }
                }
                Text(item.detail)
                    .font(.dsCaption)
                    .foregroundStyle(DS.text2)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(item.detail)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 6) {
                Text(Fmt.bytes(item.size))
                    .font(.dsValue)
                    .foregroundStyle(DS.text)
                    .monospacedDigit()
                if item.action == .reveal {
                    Button("Show") { store.handle(item) }.buttonStyle(.ds(.secondary))
                } else {
                    Button("Clean") { store.handle(item) }.buttonStyle(.ds(.primary))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

// MARK: - Biggest files

private struct BigFilesCard: View {
    let report: StorageReport
    private let showAll = State(initialValue: false)

    var body: some View {
        if !report.bigFiles.isEmpty {
            let shown = Array(report.bigFiles.prefix(showAll.wrappedValue ? 60 : 8))
            Surface(padding: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    CardHeader(title: "Biggest files") {
                        Text("\(report.bigFiles.count) found").font(.dsCaption).foregroundStyle(DS.text3)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                    ForEach(shown) { item in
                        BigFileRow(item: item)
                    }
                    if report.bigFiles.count > 8 {
                        Button(showAll.wrappedValue ? "Show fewer" : "Show all \(report.bigFiles.count)") {
                            withAnimation(.snappy) { showAll.wrappedValue.toggle() }
                        }
                        .buttonStyle(.ds(.ghost))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 4)
            }
        }
    }
}

private struct BigFileRow: View {
    let item: BigItem
    @Environment(AppStore.self) private var store
    private let hovering = State(initialValue: false)

    var body: some View {
        HStack(spacing: 10) {
            FileIcon(path: item.path, size: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.dsBodyMedium).foregroundStyle(DS.text).lineLimit(1).truncationMode(.middle)
                Text(subtitle).font(.dsCaption).foregroundStyle(DS.text3).lineLimit(1).truncationMode(.head)
            }
            Spacer(minLength: 6)
            if hovering.wrappedValue {
                IconButton(symbol: "magnifyingglass", help: "Show in Finder") { store.reveal(item.path) }
                IconButton(symbol: "trash", help: "Move to Trash", tint: DS.bad) { store.confirmTrash(item) }
            }
            Text(Fmt.bytes(item.size))
                .font(.dsValue)
                .foregroundStyle(DS.text)
                .monospacedDigit()
                .frame(width: 66, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(hovering.wrappedValue ? DS.raised.opacity(0.7) : Color.clear,
                    in: RoundedRectangle(cornerRadius: DS.Radius.tile, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering.wrappedValue = $0 }
        .onTapGesture(count: 2) { store.reveal(item.path) }
    }

    private var subtitle: String {
        var text = item.folder
        if let opened = item.lastOpened {
            text += " · opened \(Fmt.ago(opened))"
        } else if let modified = item.modified {
            text += " · modified \(Fmt.ago(modified))"
        }
        return text
    }
}

// MARK: - Folders

private struct FoldersCard: View {
    let report: StorageReport
    @Environment(AppStore.self) private var store
    private let libraryExpanded = State(initialValue: false)

    var body: some View {
        let folders = Array(report.folders.prefix(10))
        let top = Double(max(folders.first?.size ?? 1, 1))
        if !folders.isEmpty {
            Surface {
                VStack(alignment: .leading, spacing: 11) {
                    CardHeader(title: "Where your space goes") {
                        Text("\(Fmt.bytes(report.homeBytes)) in home").font(.dsCaption).foregroundStyle(DS.text3)
                    }
                    ForEach(folders) { folder in
                        let isLibrary = folder.name == "Library"
                        FolderRow(name: folder.name, size: folder.size, fraction: Double(folder.size) / top,
                                  expandable: isLibrary, expanded: libraryExpanded.wrappedValue) {
                            if isLibrary {
                                withAnimation(.snappy) { libraryExpanded.wrappedValue.toggle() }
                            } else {
                                store.reveal(folder.path)
                            }
                        }
                        if isLibrary, libraryExpanded.wrappedValue {
                            ForEach(report.libraryFolders.prefix(8)) { sub in
                                FolderRow(name: sub.name, size: sub.size, fraction: Double(sub.size) / top, indent: true) {
                                    store.reveal(sub.path)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct FolderRow: View {
    let name: String
    let size: Int64
    let fraction: Double
    var indent = false
    var expandable = false
    var expanded = false
    let action: () -> Void
    private let hovering = State(initialValue: false)

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    Image(systemName: expandable ? (expanded ? "chevron.down" : "chevron.right") : "folder")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(DS.text3)
                        .frame(width: 14)
                    Text(name)
                        .font(indent ? .dsBody : .dsBodyMedium)
                        .foregroundStyle(hovering.wrappedValue ? DS.accent : DS.text)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(Fmt.bytes(size))
                        .font(.dsValue)
                        .foregroundStyle(DS.text2)
                        .monospacedDigit()
                }
                Meter(fraction, color: indent ? DS.accent.opacity(0.55) : DS.accent)
                    .padding(.leading, 21)
            }
            .padding(.leading, indent ? 16 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering.wrappedValue = $0 }
        .help(expandable ? "Expand" : "Show in Finder")
    }
}

// MARK: - Apps

private struct AppSizesCard: View {
    let report: StorageReport
    @Environment(AppStore.self) private var store

    var body: some View {
        if !report.apps.isEmpty {
            let staleCutoff = Date().addingTimeInterval(-90 * 86_400)
            Surface(padding: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    CardHeader(title: "Largest apps") {
                        Text("\(Fmt.bytes(report.appsBytes)) total").font(.dsCaption).foregroundStyle(DS.text3)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                    ForEach(report.apps.prefix(10)) { app in
                        HStack(spacing: 10) {
                            FileIcon(path: app.path, size: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.name).font(.dsBodyMedium).foregroundStyle(DS.text).lineLimit(1)
                                if let used = app.lastUsed {
                                    let stale = used < staleCutoff
                                    Text(stale ? "Not opened for \(Fmt.ago(used).replacingOccurrences(of: " ago", with: ""))" : "Opened \(Fmt.ago(used))")
                                        .font(.dsCaption)
                                        .foregroundStyle(stale ? DS.warn : DS.text3)
                                }
                            }
                            Spacer()
                            Text(Fmt.bytes(app.size))
                                .font(.dsValue)
                                .foregroundStyle(DS.text)
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .rowHover()
                        .onTapGesture(count: 2) { store.reveal(app.path) }
                        .contextMenu { Button("Show in Finder") { store.reveal(app.path) } }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 4)
            }
        }
    }
}
