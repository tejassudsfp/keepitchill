import AppKit
import SwiftUI

/// `KeepItChill --demo-shots <dir>` renders the README artwork from made-up sample data (never your own Mac):
/// framed light and dark screenshots of every tab, plus a hero banner.
@MainActor
enum DemoShots {
    static func run(to directory: String) {
        let store = AppStore.shared
        DemoData.apply(to: store)
        let raw = directory + "/raw"
        try? FileManager.default.createDirectory(atPath: raw, withIntermediateDirectories: true)

        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let suffix = appearance == .aqua ? "light" : "dark"
            for tab in Tab.allCases {
                store.tab = tab
                let rawPath = "\(raw)/\(tab.rawValue.lowercased())-\(suffix).png"
                render(RootView().environment(store).background(DS.bg), size: CGSize(width: DS.width, height: DS.height),
                       appearance: appearance, to: rawPath)
                if let image = NSImage(contentsOfFile: rawPath) {
                    render(Framed(image: image, dark: appearance == .darkAqua), size: CGSize(width: DS.width + 72, height: DS.height + 72),
                           appearance: appearance, to: "\(directory)/\(tab.rawValue.lowercased())-\(suffix).png")
                }
            }
        }

        if let front = NSImage(contentsOfFile: "\(raw)/overview-dark.png"),
           let back = NSImage(contentsOfFile: "\(raw)/storage-light.png") {
            render(HeroArt(front: front, back: back), size: CGSize(width: 1600, height: 860),
                   appearance: .darkAqua, to: "\(directory)/hero.png")
        }
        exit(0)
    }

    private static func render<V: View>(_ view: V, size: CGSize, appearance: NSAppearance.Name, to path: String) {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.appearance = NSAppearance(named: appearance)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

// MARK: - Artwork

/// A screenshot as a floating window: rounded corners, hairline edge, soft shadow, transparent surround.
private struct Framed: View {
    let image: NSImage
    let dark: Bool

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .frame(width: DS.width, height: DS.height)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(dark ? Color.white.opacity(0.12) : Color.black.opacity(0.1), lineWidth: 1))
            .shadow(color: .black.opacity(dark ? 0.45 : 0.18), radius: 18, y: 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct HeroArt: View {
    let front: NSImage
    let back: NSImage

    private func hex(_ value: UInt32) -> Color { Color(nsColor: NSColor(hex: value)) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [hex(0x070B14), hex(0x0D2460), hex(0x1C55F0)],
                           startPoint: .bottomLeading, endPoint: .topTrailing)
            glow(hex(0x5CD3FF), opacity: 0.42, radius: 420).offset(x: 1020, y: -300)
            glow(hex(0x8B6CFF), opacity: 0.34, radius: 420).offset(x: -260, y: 420)
            Snowflakes()

            VStack(alignment: .leading, spacing: 22) {
                BrandMark(size: 76)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Keep It Chill")
                        .font(.system(size: 72, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    Text("A vibe check for your Mac,\nright in the menu bar.")
                        .font(.system(size: 30, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineSpacing(4)
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        HeroChip(emoji: "🌡️", text: "Live vitals")
                        HeroChip(emoji: "🩺", text: "Plain-English fixes")
                    }
                    HStack(spacing: 10) {
                        HeroChip(emoji: "🧹", text: "Storage cleanup")
                        HeroChip(emoji: "🪶", text: "Featherweight")
                    }
                }
                .padding(.top, 6)
            }
            .offset(x: 92, y: 190)

            screenshot(back).offset(x: 1150, y: 118)
            screenshot(front).offset(x: 708, y: 52)

            MenuBarStrip(itemCenterX: 908)
        }
        .clipped()
    }

    /// A soft light; a radial gradient instead of a blur so it renders offscreen.
    private func glow(_ color: Color, opacity: Double, radius: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(colors: [color.opacity(opacity), color.opacity(0)], center: .center, startRadius: 0, endRadius: radius))
            .frame(width: radius * 2, height: radius * 2)
    }

    private func screenshot(_ image: NSImage) -> some View {
        Image(nsImage: image)
            .resizable()
            .frame(width: DS.width, height: DS.height)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: 30, y: 18)
    }
}

/// A slice of a macOS menu bar, with the app's item highlighted above its window.
private struct MenuBarStrip: View {
    let itemCenterX: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 22) {
                Image(systemName: "apple.logo").font(.system(size: 15, weight: .semibold))
                Text("Finder").font(.system(size: 14, weight: .bold))
                Text("File").font(.system(size: 14))
                Text("Edit").font(.system(size: 14))
                Text("View").font(.system(size: 14))
                Spacer()
                Image(systemName: "wifi").font(.system(size: 14, weight: .semibold))
                Image(systemName: "battery.75percent").font(.system(size: 16))
                Text("Tue 9:41").font(.system(size: 14, weight: .medium))
            }
            .padding(.horizontal, 22)
            .frame(height: 34)

            HStack(spacing: 5) {
                Image(systemName: "snowflake").font(.system(size: 13, weight: .semibold))
                Text("48%").font(.system(size: 13, weight: .semibold)).monospacedDigit()
            }
            .frame(width: 72, height: 24)
            .background(Color.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .offset(x: itemCenterX - 36, y: 5)
        }
        .foregroundStyle(.white.opacity(0.92))
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: 34)
        .background(Color.black.opacity(0.22))
    }
}

private struct HeroChip: View {
    let emoji: String
    let text: String

    var body: some View {
        HStack(spacing: 7) {
            Text(emoji).font(.system(size: 17))
            Text(text).font(.system(size: 17, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 15)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.13), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18)))
    }
}

/// A light dusting of snowflakes, placed deterministically so the banner is identical on every render.
private struct Snowflakes: View {
    private static let flakes: [(CGFloat, CGFloat, CGFloat, Double)] = [
        (70, 120, 18, 0.18), (330, 90, 12, 0.14), (520, 170, 22, 0.12), (760, 110, 14, 0.2),
        (1500, 300, 20, 0.16), (1420, 760, 26, 0.12), (980, 800, 16, 0.14), (640, 720, 12, 0.18),
        (180, 780, 22, 0.12), (1210, 70, 12, 0.18), (880, 470, 10, 0.12), (420, 600, 14, 0.1),
    ]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Self.flakes.indices, id: \.self) { index in
                let flake = Self.flakes[index]
                Image(systemName: "snowflake")
                    .font(.system(size: flake.2, weight: .light))
                    .foregroundStyle(.white.opacity(flake.3))
                    .offset(x: flake.0, y: flake.1)
            }
        }
    }
}

// MARK: - Sample data

/// A believable, made-up Mac: busy but fine, one runaway process, a big Movies folder, some caches.
@MainActor
enum DemoData {
    static func apply(to store: AppStore) {
        store.frozen = true
        let gb: UInt64 = 1_073_741_824
        let home = NSHomeDirectory()

        store.machine = MachineInfo(chip: "Apple M4 Pro", memory: 24 * gb, performanceCores: 10, efficiencyCores: 4, osVersion: "macOS 26.2")
        store.coreCount = 14
        store.bootTime = Date().addingTimeInterval(-(2 * 86_400 + 4 * 3_600))

        store.cpu = CPUSnapshot(total: 0.48, user: 0.33, system: 0.15, perCore: [], load1: 7.4)
        store.gpu = 0.21
        store.memory = MemorySnapshot(total: 24 * gb, app: UInt64(10.6 * Double(gb)), wired: UInt64(3.1 * Double(gb)),
                                      compressed: UInt64(1.4 * Double(gb)), cached: 5 * gb, swapUsed: 0, swapTotal: 0, pressure: .normal)
        store.disk = DiskSnapshot(volumeName: "Macintosh HD", total: 994_662_584_320, available: 386_400_000_000,
                                  readRate: 4_200_000, writeRate: 1_150_000)
        store.network = NetworkSnapshot(downRate: 2_350_000, upRate: 310_000, totalDown: 48_000_000_000, totalUp: 6_200_000_000)
        store.power = PowerSnapshot(hasBattery: true, percent: 82, isCharging: false, onAC: false, minutesRemaining: 312,
                                    cycleCount: 128, health: 0.97, systemWatts: 9.4, adapterWatts: nil, thermal: .nominal, lowPowerMode: false)

        store.cpuHistory = series { 0.38 + 0.1 * sin($0 / 4.3) + 0.06 * sin($0 / 1.7) + ($0 > 44 ? 0.05 : 0) }
        store.memoryHistory = series { 0.62 + 0.015 * sin($0 / 6) }
        store.downHistory = series { max(0, 900_000 + 1_100_000 * sin($0 / 3.1) + 600_000 * sin($0 / 1.3)) }
        store.upHistory = series { max(0, 220_000 + 140_000 * sin($0 / 2.4)) }
        store.diskReadHistory = series { max(0, 3_000_000 + 2_500_000 * sin($0 / 2.8)) }
        store.diskWriteHistory = series { max(0, 900_000 + 700_000 * sin($0 / 3.6)) }

        store.apps = [
            app("Safari", "/Applications/Safari.app", cpu: 86, memory: 3.4, processes: 14, watts: 3.1),
            app("node", nil, cpu: 132, memory: 1.9, processes: 6, watts: 4.2),
            app("Photos", "/System/Applications/Photos.app", cpu: 41, memory: 1.2, processes: 3, watts: 1.4),
            app("Music", "/System/Applications/Music.app", cpu: 12, memory: 0.42, processes: 2, watts: 0.6),
            app("Terminal", "/System/Applications/Utilities/Terminal.app", cpu: 9.5, memory: 0.21, processes: 1, watts: 0.3),
            app("WindowServer", nil, cpu: 18, memory: 0.09, processes: 1, system: true),
            app("Mail", "/System/Applications/Mail.app", cpu: 4.1, memory: 0.38, processes: 2, watts: 0.2),
            app("Messages", "/System/Applications/Messages.app", cpu: 2.2, memory: 0.26, processes: 2, watts: 0.1),
            app("Notes", "/System/Applications/Notes.app", cpu: 1.4, memory: 0.18, processes: 1, watts: 0.05),
            app("Finder", "/System/Library/CoreServices/Finder.app", cpu: 1.1, memory: 0.31, processes: 1, watts: 0.05),
            app("Preview", "/System/Applications/Preview.app", cpu: 0.6, memory: 0.12, processes: 1, watts: 0.02),
            app("Calendar", "/System/Applications/Calendar.app", cpu: 0.4, memory: 0.11, processes: 1, watts: 0.02),
        ]
        store.appNetwork = ["Safari": NetRate(down: 1_900_000, up: 120_000), "Music": NetRate(down: 320_000, up: 8_000),
                            "Mail": NetRate(down: 60_000, up: 12_000)]
        store.networkMeasured = true
        store.selfCPU = 0.6
        store.selfMemory = 31 * 1_048_576

        store.chill = ChillScore(score: 72)
        store.insights = [
            Insight(id: "demo.node", severity: .warning, symbol: "flame",
                    title: "node is working hard",
                    detail: "Using 132% CPU across 6 processes for 7 min. If you're not using it, quitting will cool things down.",
                    buttons: [InsightButton(label: "Quit node", action: .quitApp("node")),
                              InsightButton(label: "See apps", action: .showApps(.cpu))]),
            Insight(id: "demo.clean", severity: .info, symbol: "sparkles",
                    title: "11.4 GB is easy to free up",
                    detail: "Caches, logs and build leftovers that apps rebuild on their own.",
                    buttons: [InsightButton(label: "Review", action: .showTab(.storage))]),
        ]

        let g: Int64 = 1_000_000_000
        store.report = StorageReport(
            scannedAt: Date().addingTimeInterval(-42 * 60), duration: 38, homeBytes: 412 * g, fileCount: 1_284_330,
            bigFiles: [
                big(home + "/Movies/Drone footage 4K.mov", 6.42, openedDaysAgo: 240),
                big(home + "/Downloads/ubuntu-24.04-desktop-arm64.iso", 2.61, openedDaysAgo: 95),
                big(home + "/Documents/Podcast/Episode 42 raw.wav", 2.08, openedDaysAgo: 31),
                big(home + "/Downloads/Design assets.zip", 1.74, openedDaysAgo: 12),
                big(home + "/Music/Sample Packs/Drum kits.zip", 1.21, openedDaysAgo: 180),
                big(home + "/Downloads/GarageBand Sound Library.dmg", 0.98, openedDaysAgo: 400),
                big(home + "/Movies/Birthday montage.mp4", 0.84, openedDaysAgo: 60),
                big(home + "/Documents/Archive 2023.zip", 0.71, openedDaysAgo: 500),
            ],
            folders: [
                folder(home + "/Developer", "Developer", 118.4), folder(home + "/Movies", "Movies", 86.2),
                folder(home + "/Library", "Library", 64.9), folder(home + "/Pictures", "Pictures", 52.3),
                folder(home + "/Downloads", "Downloads", 31.7), folder(home + "/Music", "Music", 24.8),
                folder(home + "/Documents", "Documents", 18.6), folder(home + "/Desktop", "Desktop", 6.1),
                folder(home + "/.npm", ".npm", 3.9), folder(home + "/.cache", ".cache", 2.4),
            ],
            libraryFolders: [
                folder(home + "/Library/Application Support", "Application Support", 28.4),
                folder(home + "/Library/Caches", "Caches", 14.2),
                folder(home + "/Library/Developer", "Developer", 12.7),
                folder(home + "/Library/Containers", "Containers", 6.3),
            ],
            apps: [
                folder("/Applications/GarageBand.app", "GarageBand", 3.1, usedDaysAgo: 150),
                folder("/Applications/iMovie.app", "iMovie", 2.9, usedDaysAgo: 20),
                folder("/Applications/Safari.app", "Safari", 0.42, usedDaysAgo: 0),
            ],
            appsBytes: 38 * g,
            reclaimables: [
                reclaim("derived", "Xcode build data", "DerivedData from old builds. Xcode rebuilds it when needed.", "hammer", 6.8, safe: true),
                reclaim("installers", "Installers & disk images", "9 .dmg/.pkg/.iso files you've most likely already installed.", "opticaldiscdrive", 5.3, action: .trashItems, safe: false),
                reclaim("node", "node_modules folders", "41 projects. Biggest: web-app (812 MB), api (604 MB), docs (390 MB).", "folder.badge.gearshape", 4.1, action: .reveal, safe: false),
                reclaim("caches", "App caches", "Temporary files apps rebuild when they need them. macOS system caches are left alone.", "shippingbox", 3.2, safe: true),
                reclaim("downloads", "Old downloads", "Files in Downloads you haven't opened in over 3 months.", "arrow.down.circle", 2.7, action: .reveal, safe: false),
                reclaim("npm", "npm cache", "Packages npm downloads again when needed.", "shippingbox.circle", 1.4, safe: true),
            ])
    }

    private static func series(_ f: (Double) -> Double) -> [Double] {
        (0..<60).map { f(Double($0)) }
    }

    private static func app(_ name: String, _ path: String?, cpu: Double, memory: Double, processes: Int,
                            watts: Double = 0, system: Bool = false) -> AppUsage {
        AppUsage(id: name, name: name, appPath: path, executablePath: path ?? "/usr/local/bin/\(name)",
                 pids: (0..<processes).map { Int32(1000 + $0) }, ownPids: [], cpu: cpu,
                 memory: UInt64(memory * 1_073_741_824), energyW: watts, hasEnergy: watts > 0,
                 canQuit: !system, isSystem: system)
    }

    private static func big(_ path: String, _ gigabytes: Double, openedDaysAgo days: Double) -> BigItem {
        BigItem(path: path, size: Int64(gigabytes * 1e9), modified: nil,
                lastOpened: Date().addingTimeInterval(-days * 86_400), isPackage: false)
    }

    private static func folder(_ path: String, _ name: String, _ gigabytes: Double, usedDaysAgo days: Double? = nil) -> FolderUsage {
        FolderUsage(path: path, name: name, size: Int64(gigabytes * 1e9),
                    lastUsed: days.map { Date().addingTimeInterval(-$0 * 86_400) })
    }

    private static func reclaim(_ id: String, _ title: String, _ detail: String, _ symbol: String, _ gigabytes: Double,
                                action: Reclaimable.Action = .trashContents, safe: Bool) -> Reclaimable {
        Reclaimable(id: id, title: title, detail: detail, symbol: symbol, size: Int64(gigabytes * 1e9),
                    paths: [], action: action, safe: safe)
    }
}
