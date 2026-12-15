import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var settings = store.settings
        VStack(alignment: .leading, spacing: DS.Space.l) {
            SettingsGroup(title: "Menu bar") {
                SettingRow(symbol: "menubar.rectangle", title: "Show in menu bar") {
                    Picker("", selection: $settings.menuBarMode) {
                        ForEach(MenuBarMode.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Hairline(inset: 52)
                SettingRow(symbol: "timer", title: "Refresh every") {
                    Picker("", selection: $settings.refreshInterval) {
                        Text("1 second").tag(1.0)
                        Text("2 seconds").tag(2.0)
                        Text("5 seconds").tag(5.0)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            SettingsGroup(title: "Storage") {
                SettingRow(symbol: "arrow.clockwise", title: "Rescan automatically") {
                    Picker("", selection: $settings.autoScan) {
                        ForEach(AutoScan.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Hairline(inset: 52)
                SettingRow(symbol: "doc", title: "Count files as big from") {
                    Picker("", selection: $settings.bigFileThresholdMB) {
                        Text("100 MB").tag(100)
                        Text("250 MB").tag(250)
                        Text("500 MB").tag(500)
                        Text("1 GB").tag(1000)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            SettingsGroup(title: "Apple Intelligence") {
                SettingRow(symbol: "apple.intelligence", title: "Ask and explain") {
                    Toggle("", isOn: $settings.aiEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(DS.accent)
                        .labelsHidden()
                        .disabled(store.aiStatus == .unsupported)
                }
                SettingNote(text: store.aiStatus == .available
                    ? "Answer questions about your Mac, explain apps and summarise your day. Runs on this Mac only; nothing you ask is sent anywhere."
                    : store.aiStatus.message)
            }

            SettingsGroup(title: "History") {
                SettingRow(symbol: "clock.arrow.circlepath", title: "Keep a week of history") {
                    Toggle("", isOn: $settings.recordHistory)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(DS.accent)
                        .labelsHidden()
                }
                Hairline(inset: 52)
                SettingRow(symbol: "internaldrive", title: "Saved on this Mac") {
                    HStack(spacing: 8) {
                        Text(Fmt.bytes(store.historyStore.size())).font(.dsCaption).foregroundStyle(DS.text3).monospacedDigit()
                        Button("Clear") { store.clearHistory() }.buttonStyle(.ds(.secondary))
                    }
                }
                SettingNote(text: "A summary every minute: usage, the score and the busiest apps. Older than \(HistoryStore.keepDays) days is deleted.")
            }

            SettingsGroup(title: "Updates") {
                SettingRow(symbol: "arrow.down.circle", title: "Check for updates daily") {
                    Toggle("", isOn: Binding(get: { settings.checkForUpdates }, set: {
                        settings.checkForUpdates = $0
                        if $0 { store.checkForUpdates(manual: false) }
                    }))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(DS.accent)
                        .labelsHidden()
                }
                Hairline(inset: 52)
                SettingRow(symbol: "arrow.triangle.2.circlepath", title: store.availableUpdate.map { "Version \($0.version) is available" } ?? "Latest version") {
                    if let update = store.availableUpdate {
                        Button("Download") { NSWorkspace.shared.open(update.url) }.buttonStyle(.ds(.primary))
                    } else {
                        Button(store.isCheckingForUpdates ? "Checking…" : "Check now") { store.checkForUpdates(manual: true) }
                            .buttonStyle(.ds(.secondary))
                            .disabled(store.isCheckingForUpdates)
                    }
                }
                SettingNote(text: "Asks GitHub for the newest release. Off unless you turn it on; nothing about you or your Mac is sent.")
            }

            SettingsGroup(title: "General") {
                SettingRow(symbol: "bell", title: "Notify me about problems") {
                    Toggle("", isOn: Binding(get: { settings.notificationsEnabled }, set: { store.setNotifications($0) }))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(DS.accent)
                        .labelsHidden()
                }
                Hairline(inset: 52)
                SettingRow(symbol: "power", title: "Open at login") {
                    Toggle("", isOn: Binding(get: { store.launchAtLogin }, set: { store.setLaunchAtLogin($0) }))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(DS.accent)
                        .labelsHidden()
                }
            }

            SettingsGroup(title: "About") {
                HStack(alignment: .top, spacing: DS.Space.m) {
                    BrandMark(size: 30)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("Keep It Chill").font(.dsHeadline).foregroundStyle(DS.text)
                            Spacer()
                            Pill(text: "\(Fmt.cpu(store.selfCPU)) CPU · \(Fmt.memory(store.selfMemory))", color: DS.good)
                        }
                        Text("Samples every few seconds, slows down while this window is closed, and only scans storage at low priority when your Mac is idle. Nothing is deleted without asking: cleanups go to the Trash so you can undo them.")
                            .font(.dsCaption)
                            .foregroundStyle(DS.text2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(14)
            }

            HStack {
                Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")")
                    .font(.dsCaption)
                    .foregroundStyle(DS.text3)
                Spacer()
                Button("Quit Keep It Chill") { NSApp.terminate(nil) }
                    .buttonStyle(.ds(.secondary))
            }
            .padding(.horizontal, 2)
        }
    }
}

private struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Overline(text: title).padding(.horizontal, 4)
            Surface(padding: 0) {
                VStack(spacing: 0) { content() }
            }
        }
    }
}

private struct SettingNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.dsCaption)
            .foregroundStyle(DS.text3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 52)
            .padding(.trailing, 14)
            .padding(.bottom, 10)
    }
}

private struct SettingRow<Control: View>: View {
    let symbol: String
    let title: String
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(spacing: DS.Space.m) {
            IconTile(symbol: symbol, size: 26)
            Text(title).font(.dsBody).foregroundStyle(DS.text)
            Spacer()
            control()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}
