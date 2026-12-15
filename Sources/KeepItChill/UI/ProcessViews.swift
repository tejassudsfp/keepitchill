import SwiftUI

// MARK: - App page additions

/// "Started from Warp · running for 3 h", under an app's name.
struct AppOrigin: View {
    let app: AppUsage
    @Environment(AppStore.self) private var store

    var body: some View {
        let parts = origin
        if !parts.isEmpty {
            HStack(spacing: 4) {
                ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                    if index > 0 { Text("·").foregroundStyle(DS.text3) }
                    if let id = part.link {
                        Button(part.text) { withAnimation(Nav.animation) { store.open(.app(id)) } }
                            .buttonStyle(.plain)
                            .foregroundStyle(DS.accent)
                    } else {
                        Text(part.text).foregroundStyle(DS.text2)
                    }
                }
            }
            .font(.dsCaption)
            .lineLimit(1)
        }
    }

    private var origin: [(text: String, link: String?)] {
        var parts: [(String, String?)] = []
        if let name = app.launchedByName, let id = app.launchedBy { parts.append(("Started from \(name)", id)) }
        if let started = app.startedAt {
            parts.append(("Running for \(Fmt.duration(Date().timeIntervalSince(started)))", nil))
        }
        return parts
    }
}

/// Command-line tools and servers this app started (node, python, claude… from a terminal or editor),
/// so you can see what a terminal is really costing.
struct LaunchedCard: View {
    let app: AppUsage
    @Environment(AppStore.self) private var store

    var body: some View {
        let children = store.apps.filter { $0.launchedBy == app.id }.sorted { $0.cpu > $1.cpu }
        if !children.isEmpty {
            let cpu = children.reduce(0) { $0 + $1.cpu }
            let memory = children.reduce(UInt64(0)) { $0 + $1.memory }
            TopAppsCard(title: "Started from \(app.name)",
                        apps: Array(children.prefix(6)),
                        measure: { $0.cpu },
                        primary: { Fmt.cpu($0.cpu) },
                        secondary: { Fmt.memory($0.memory) },
                        footnote: "Together with \(app.name) itself: \(Fmt.cpu(cpu + app.cpu)) CPU and \(Fmt.memory(memory + app.memory)) memory. These run on their own, so quitting \(app.name) may not stop them.")
        }
    }
}

/// Apple Intelligence explains what an app is and whether its usage is normal.
struct ExplainCard: View {
    let app: AppUsage
    @Environment(AppStore.self) private var store

    var body: some View {
        if store.aiReady {
            let explanation = store.explanations[app.id]
            Surface(glow: DS.violet) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("What is this?").font(.dsHeadline).foregroundStyle(DS.text)
                        Spacer()
                        if explanation?.done == true {
                            Button("Ask again") { store.explain(app) }.buttonStyle(.ds(.ghost))
                        }
                    }
                    if explanation == nil {
                        Button {
                            store.explain(app)
                        } label: {
                            Label("Explain with Apple Intelligence", systemImage: "apple.intelligence")
                        }
                        .buttonStyle(.ds(.secondary))
                    } else {
                        AIBody(text: explanation)
                        if explanation?.done == true, explanation?.failed == false { AIBadge() }
                    }
                }
            }
        }
    }
}

/// Today's totals for one app, from history.
struct AppHistoryCard: View {
    let app: AppUsage
    @Environment(AppStore.self) private var store

    var body: some View {
        if store.settings.recordHistory, let hog = store.appHistory(app.id), hog.minutes >= 5 {
            DetailCard(title: "Last 24 hours", note: "seen for \(Fmt.duration(Double(hog.minutes) * 60))") {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow {
                        StatBlock(label: "CPU time", value: hog.coreMinutes < 1 ? "<1 min" : Fmt.duration(hog.coreMinutes * 60))
                        StatBlock(label: "Average", value: Fmt.cpu(hog.averageCPU), caption: "while busy")
                        StatBlock(label: "Peak memory", value: Fmt.memory(UInt64(hog.peakMemoryMB * 1e6)))
                    }
                }
            }
        }
    }
}

/// TCP ports the app's processes listen on: dev servers, databases, sync services.
struct PortsCard: View {
    let app: AppUsage
    @Environment(AppStore.self) private var store

    var body: some View {
        let ports = listening
        if !ports.isEmpty {
            DetailCard(title: "Listening for connections", note: "\(ports.count) port\(ports.count == 1 ? "" : "s")") {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(ports.prefix(8).enumerated()), id: \.offset) { index, entry in
                        if index > 0 { Hairline() }
                        HStack(spacing: 8) {
                            Text(String(entry.port.port)).font(.dsValue).foregroundStyle(DS.text).monospacedDigit()
                                .frame(width: 48, alignment: .leading)
                            Text(entry.process).font(.dsCaption).foregroundStyle(DS.text2).lineLimit(1)
                            Spacer(minLength: 8)
                            Pill(text: entry.port.isLocalOnly ? "This Mac only" : "Network",
                                 color: entry.port.isLocalOnly ? DS.text3 : DS.warn)
                            if entry.port.isLocalOnly || entry.port.address == "*" {
                                IconButton(symbol: "safari", help: "Open localhost:\(entry.port.port) in your browser") {
                                    if let url = URL(string: "http://localhost:\(entry.port.port)") { NSWorkspace.shared.open(url) }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    Text("“Network” means other devices on your Wi-Fi can try to connect.")
                        .font(.dsCaption)
                        .foregroundStyle(DS.text3)
                        .padding(.top, 6)
                }
            }
        }
    }

    private var listening: [(port: ListeningPort, process: String)] {
        store.processes.filter { $0.appID == app.id }
            .flatMap { process in (store.ports[process.pid] ?? []).map { ($0, process.name) } }
            .sorted { $0.0.port < $1.0.port }
    }
}

// MARK: - Docker

struct ContainersCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        if let docker = store.docker {
            Surface(padding: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Containers").font(.dsHeadline).foregroundStyle(DS.text)
                        Spacer()
                        Text("\(docker.containers.count) running · \(docker.engine)").font(.dsCaption).foregroundStyle(DS.text3)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                    if docker.containers.isEmpty {
                        Text("No containers running.")
                            .font(.dsBody)
                            .foregroundStyle(DS.text2)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                    }
                    ForEach(Array(docker.containers.prefix(10).enumerated()), id: \.element.id) { index, container in
                        if index > 0 { Hairline(inset: 14) }
                        ContainerRow(container: container)
                    }
                    Text("CPU is measured inside Docker's virtual machine, as a share of one core.")
                        .font(.dsCaption)
                        .foregroundStyle(DS.text3)
                        .padding(.horizontal, 14)
                        .padding(.top, 6)
                }
                .padding(.bottom, 10)
            }
        }
    }
}

private struct ContainerRow: View {
    let container: ContainerUsage
    @Environment(AppStore.self) private var store
    private let hovering = State(initialValue: false)

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(container.name).font(.dsBodyMedium).foregroundStyle(DS.text).lineLimit(1).truncationMode(.middle)
                Text(subtitle).font(.dsCaption).foregroundStyle(DS.text3).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if hovering.wrappedValue {
                Button("Stop") { store.confirmStop(container) }.buttonStyle(.ds(.secondary))
            } else {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(Fmt.cpu(container.cpu))
                        .font(.dsValue)
                        .foregroundStyle(Status.of(container.cpu / 300, warn: 0.5, bad: 1).valueColor)
                        .monospacedDigit()
                    Text(Fmt.memory(container.memory)).font(.dsCaption).foregroundStyle(DS.text2).monospacedDigit()
                }
            }
        }
        .frame(minHeight: 30)
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .onHover { hovering.wrappedValue = $0 }
    }

    private var subtitle: String {
        var parts = [container.shortImage]
        if let project = container.project { parts.insert(project, at: 0) }
        if !container.ports.isEmpty { parts.append("port \(container.ports.map(String.init).joined(separator: ", "))") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - What keeps the Mac awake

struct AwakeCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let reasons = store.awake
        let stoppable = reasons.filter(store.canStop)
        Surface(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Keeping your Mac awake").font(.dsHeadline).foregroundStyle(DS.text)
                    Spacer()
                    if stoppable.count > 1 {
                        Button("Stop all") { store.confirmStop(stoppable) }.buttonStyle(.ds(.ghost))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 4)
                if reasons.isEmpty {
                    Text("Nothing. Your Mac can sleep normally when you leave it.")
                        .font(.dsBody)
                        .foregroundStyle(DS.text2)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                }
                ForEach(Array(reasons.prefix(8).enumerated()), id: \.element.id) { index, reason in
                    if index > 0 { Hairline(inset: 14) }
                    AwakeRow(reason: reason, name: store.awakeName(reason), canStop: store.canStop(reason),
                             appID: store.awakeApp(reason))
                }
                Text("Apps ask macOS to stay awake while they work: downloads, calls, builds. Leftover ones drain the battery and stop your Mac from sleeping.")
                    .font(.dsCaption)
                    .foregroundStyle(DS.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.top, 6)
            }
            .padding(.bottom, 10)
        }
    }
}

private struct AwakeRow: View {
    let reason: AwakeReason
    let name: String
    let canStop: Bool
    let appID: String?
    @Environment(AppStore.self) private var store

    var body: some View {
        if let appID, !canStop {
            Button {
                withAnimation(Nav.animation) { store.open(.app(appID)) }
            } label: {
                row.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .rowHover()
        } else {
            row
        }
    }

    private var row: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: reason.preventsDisplaySleep ? "display" : "moon.zzz")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(reason.isExpected ? DS.text3 : DS.warn)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.dsBodyMedium).foregroundStyle(DS.text).lineLimit(1)
                Text(detail).font(.dsCaption).foregroundStyle(DS.text3).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if canStop {
                Button("Stop") { store.confirmStop([reason]) }.buttonStyle(.ds(.secondary))
            } else if appID != nil {
                Disclosure()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    private var detail: String {
        var parts = [reason.reason]
        parts.append(reason.preventsDisplaySleep ? "keeps the screen on" : "stops sleep")
        if let since = reason.since {
            let age = Date().timeIntervalSince(since)
            parts.append(age < 60 ? "just now" : "for \(Fmt.duration(age))")
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Process line extras

/// The command line of one of your processes, shown when you expand its row.
struct CommandLineText: View {
    let pid: Int32

    var body: some View {
        if let command = ProcessInspector.commandLine(pid) {
            Text(command)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(DS.text2)
                .lineLimit(4)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else {
            Text("macOS doesn't share the command line of processes run by other users.")
                .font(.dsCaption)
                .foregroundStyle(DS.text3)
        }
    }
}
