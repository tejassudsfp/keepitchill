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

            ScrollView {
                Group {
                    switch store.tab {
                    case .overview: OverviewView()
                    case .apps: AppsView()
                    case .storage: StorageView()
                    case .settings: SettingsView()
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, DS.Space.m)
                .padding(.bottom, DS.Space.l)
            }
            .scrollIndicators(.never)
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
        .background(WindowVisibilityObserver { store.setVisible($0) })
        .onAppear { store.setVisible(true) }
        .onDisappear { store.setVisible(false) }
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
            IconButton(symbol: "power", help: "Quit Keep It Chill") { NSApp.terminate(nil) }
        }
    }
}
