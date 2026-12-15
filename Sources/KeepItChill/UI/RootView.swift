import SwiftUI

struct RootView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 0) {
            HeaderView()
                .padding(.horizontal, DS.Space.l)
                .padding(.top, 14)
                .padding(.bottom, DS.Space.m)

            Segmented(options: Tab.allCases.map {
                SegmentOption(value: $0, label: $0 == .settings ? nil : $0.rawValue, symbol: $0.symbol)
            }, selection: $store.tab)
                .padding(.horizontal, 14)
                .padding(.bottom, DS.Space.s)

            Hairline()

            if let detail = store.detail {
                DetailBar(detail: detail)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                Hairline()
            }

            // A ZStack so the old and new page cross-fade in place, and a fresh id so each page starts at the top.
            ZStack {
                ScrollView {
                    Group {
                        if let detail = store.detail {
                            DetailView(detail: detail)
                        } else {
                            switch store.tab {
                            case .overview: OverviewView()
                            case .apps: AppsView()
                            case .storage: StorageView()
                            case .settings: SettingsView()
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, DS.Space.m)
                    .padding(.bottom, DS.Space.l)
                }
                .scrollIndicators(.never)
                .id(pageKey)
                .transition(.opacity)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(width: DS.width, height: DS.height)
        .background(DS.bg)
        .overlay {
            if let confirmation = store.confirmation {
                ConfirmOverlay(confirmation: confirmation,
                               onCancel: { store.confirmation = nil },
                               onConfirm: { store.confirmation = nil; confirmation.onConfirm() })
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = store.toast, store.confirmation == nil {
                ToastView(toast: toast) { store.toast = nil }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.22), value: store.toast?.id)
        .animation(.easeOut(duration: 0.15), value: store.confirmation?.id)
        .animation(Nav.animation, value: store.path)
        .background(WindowVisibilityObserver { store.setVisible($0) })
        .onAppear { store.setVisible(true) }
        .onDisappear { store.setVisible(false) }
    }
}

extension RootView {
    private var pageKey: String {
        store.detail.map { String(describing: $0) } ?? store.tab.rawValue
    }
}

private struct HeaderView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let status = Status.of(score: store.chill.score)
        HStack(spacing: 10) {
            BrandMark(size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text("Keep It Chill").font(.dsHeadline).foregroundStyle(DS.text)
                Text(store.isScanning ? "Scanning storage…" : "\(store.machine.chip) · \(Fmt.memory(store.machine.memory))")
                    .font(.dsCaption)
                    .foregroundStyle(DS.text3)
                    .lineLimit(1)
            }
            Spacer()
            Pill(text: store.chill.label, color: status.color, dot: true)
            if store.settings.aiEnabled, store.aiStatus != .unsupported {
                IconButton(symbol: "apple.intelligence", help: "Ask your Mac") {
                    withAnimation(Nav.animation) {
                        if store.detail != .ask { store.tab = .overview; store.open(.ask) }
                    }
                }
            }
            IconButton(symbol: "power", help: "Quit Keep It Chill") { NSApp.terminate(nil) }
        }
    }
}
