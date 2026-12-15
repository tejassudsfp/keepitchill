import SwiftUI

@main
struct KeepItChillApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        Diagnostics.runIfRequested()
    }

    var body: some Scene {
        MenuBarExtra {
            RootView()
                .environment(AppStore.shared)
        } label: {
            MenuBarLabel(store: AppStore.shared)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if let index = args.firstIndex(of: "--demo-shots") {
            DemoShots.run(to: args.count > index + 1 ? args[index + 1] : NSTemporaryDirectory())
            return
        }
        if let index = args.firstIndex(of: "--snapshot") {
            let directory = args.count > index + 1 ? args[index + 1] : NSTemporaryDirectory()
            Task { await Diagnostics.snapshot(to: directory) }
            return
        }
        AppStore.shared.start()
    }
}

/// What sits in the menu bar: a temperature-style icon that reflects the chill score, plus optional live numbers.
struct MenuBarLabel: View {
    let store: AppStore

    var body: some View {
        let icon = Image(systemName: store.chill.symbol)
        let cpu = Int((store.cpu.total * 100).rounded())
        let ram = Int((store.memory.usedFraction * 100).rounded())
        switch store.settings.menuBarMode {
        case .icon: icon
        case .cpu: Text("\(icon) \(cpu)%")
        case .cpuMemory: Text("\(icon) \(cpu)% · \(ram)%")
        case .score: Text("\(icon) \(store.chill.score)")
        }
    }
}
