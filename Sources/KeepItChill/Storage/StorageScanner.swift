import CoreServices
import Darwin
import Foundation

// MARK: - Models

struct BigItem: Codable, Identifiable, Hashable {
    var id: String { path }
    let path: String
    let size: Int64
    let modified: Date?
    var lastOpened: Date?
    let isPackage: Bool

    var name: String { (path as NSString).lastPathComponent }
    var folder: String { Fmt.path((path as NSString).deletingLastPathComponent) }
}

struct FolderUsage: Codable, Identifiable, Hashable {
    var id: String { path }
    let path: String
    let name: String
    let size: Int64
    var lastUsed: Date?
}

struct Reclaimable: Codable, Identifiable, Hashable {
    enum Action: String, Codable { case trashContents, trashItems, reveal }
    let id: String
    let title: String
    let detail: String
    let symbol: String
    var size: Int64
    var paths: [String]
    let action: Action
    /// Safe = regenerated automatically; nothing personal is lost.
    let safe: Bool
}

struct StorageReport: Codable {
    var scannedAt: Date
    var duration: TimeInterval
    var homeBytes: Int64
    var fileCount: Int
    var bigFiles: [BigItem]
    var folders: [FolderUsage]
    var libraryFolders: [FolderUsage]
    var apps: [FolderUsage]
    var appsBytes: Int64
    var reclaimables: [Reclaimable]

    var safeReclaimableBytes: Int64 { reclaimables.filter(\.safe).reduce(0) { $0 + $1.size } }

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("KeepItChill", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("storage-report.json")
    }

    static func load() -> StorageReport? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(StorageReport.self, from: data)
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(self) { try? data.write(to: Self.fileURL, options: .atomic) }
    }
}

struct ScanProgress: Equatable {
    var files = 0
    var bytes: Int64 = 0
    var location = ""
}

// MARK: - Known space hogs

private struct KnownLocation {
    let key: String
    let relativePath: String
    let title: String
    let detail: String
    let symbol: String
    let action: Reclaimable.Action
    let safe: Bool

    static let all: [KnownLocation] = [
        .init(key: "caches", relativePath: "Library/Caches", title: "App caches",
              detail: "Temporary files apps rebuild when they need them. macOS system caches are left alone.",
              symbol: "shippingbox", action: .trashContents, safe: true),
        .init(key: "logs", relativePath: "Library/Logs", title: "Logs & crash reports",
              detail: "Diagnostic files apps pile up over time.",
              symbol: "doc.text.magnifyingglass", action: .trashContents, safe: true),
        .init(key: "derivedData", relativePath: "Library/Developer/Xcode/DerivedData", title: "Xcode build data",
              detail: "Xcode recreates this the next time you build.",
              symbol: "hammer", action: .trashContents, safe: true),
        .init(key: "deviceSupport", relativePath: "Library/Developer/Xcode/iOS DeviceSupport", title: "iOS device support files",
              detail: "Downloaded again automatically when you plug in a device.",
              symbol: "iphone", action: .trashContents, safe: true),
        .init(key: "npm", relativePath: ".npm/_cacache", title: "npm cache",
              detail: "Packages npm downloads again when needed.",
              symbol: "shippingbox.circle", action: .trashContents, safe: true),
        .init(key: "yarn", relativePath: ".yarn/berry/cache", title: "Yarn cache",
              detail: "Packages Yarn downloads again when needed.",
              symbol: "shippingbox.circle", action: .trashContents, safe: true),
        .init(key: "gradle", relativePath: ".gradle/caches", title: "Gradle cache",
              detail: "Build dependencies Gradle downloads again when needed.",
              symbol: "shippingbox.circle", action: .trashContents, safe: true),
        .init(key: "cargo", relativePath: ".cargo/registry", title: "Rust crate cache",
              detail: "Cargo fetches these again on the next build.",
              symbol: "shippingbox.circle", action: .trashContents, safe: true),
        .init(key: "archives", relativePath: "Library/Developer/Xcode/Archives", title: "Xcode archives",
              detail: "Old app builds. Keep any you may need for crash reports.",
              symbol: "archivebox", action: .reveal, safe: false),
        .init(key: "simulators", relativePath: "Library/Developer/CoreSimulator", title: "iOS simulators",
              detail: "Run `xcrun simctl delete unavailable` to drop outdated ones.",
              symbol: "ipad.and.iphone", action: .reveal, safe: false),
        .init(key: "huggingface", relativePath: ".cache/huggingface", title: "Hugging Face models",
              detail: "Downloaded AI models. Delete the ones you no longer use.",
              symbol: "brain", action: .reveal, safe: false),
        .init(key: "ollama", relativePath: ".ollama/models", title: "Ollama models",
              detail: "Remove models you don't use with `ollama rm <name>`.",
              symbol: "brain.head.profile", action: .reveal, safe: false),
        .init(key: "backups", relativePath: "Library/Application Support/MobileSync/Backup", title: "iPhone & iPad backups",
              detail: "Old device backups. Manage them from Finder › your device.",
              symbol: "externaldrive.badge.timemachine", action: .reveal, safe: false),
        .init(key: "pnpm", relativePath: "Library/pnpm/store", title: "pnpm store",
              detail: "Run `pnpm store prune` to drop packages no project uses.",
              symbol: "shippingbox", action: .reveal, safe: false),
    ]
}

// MARK: - Scanner

/// Walks the home folder once, depth-first, keeping only aggregates in memory.
/// Runs on a background queue at low priority so it never fights with what you're doing.
final class StorageScanner: @unchecked Sendable {  // mutable state is local to run(); cancel flag is locked
    private let lock = NSLock()
    private var cancelled = false
    private let threshold: Int64

    init(thresholdBytes: Int64) { threshold = thresholdBytes }

    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }

    private enum RangeKind { case package, nodeModules, buildOutput, watched(String) }
    /// A folder whose contents are being summed while the walk is inside it.
    /// `size` = physical bytes (shared data counted once); `freeable` = bytes deleting it would release.
    private struct OpenRange {
        let path: String; let prefix: String; let kind: RangeKind; let modified: Date?
        var size: Int64 = 0; var freeable: Int64 = 0
    }

    func run(progress: @escaping (ScanProgress) -> Void) -> StorageReport? {
        let started = Date()
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.standardizedFileURL.path
        let oldCutoff = Date().addingTimeInterval(-90 * 86_400)
        let installerExtensions: Set<String> = ["dmg", "pkg", "iso", "xip", "mpkg"]

        // Privacy-protected or other apps' data: skipping avoids surprise permission prompts.
        let skip: Set<String> = Set([
            ".Trash", "Library/Containers", "Library/Group Containers", "Library/CloudStorage", "Library/Mail",
            "Library/Messages", "Library/Safari", "Library/Biome", "Library/Metadata", "Library/Suggestions",
            "Library/Cookies", "Library/HomeKit", "Library/IdentityServices", "Library/Accounts", "Library/Calendars",
            "Library/Reminders", "Library/Daemon Containers", "Library/Autosave Information", "Library/Trial",
            "Library/PersonalizationPortrait", "Library/Sharing", "Library/DuetExpertCenter", "Library/Photos",
            "Library/Application Support/AddressBook", "Library/Application Support/CallHistoryDB",
            "Library/Application Support/com.apple.TCC", "Library/Application Support/Knowledge",
            "Library/Application Support/FileProvider", "Library/Application Support/CloudDocs",
            "Library/Application Support/com.apple.sharedfilelist",
        ].map { home + "/" + $0 })
        var watched: [String: String] = [:]
        for location in KnownLocation.all { watched[home + "/" + location.relativePath] = location.key }

        var fileCount = 0, itemCount = 0
        var totalBytes: Int64 = 0
        var topSizes: [String: Int64] = [:]
        var librarySizes: [String: Int64] = [:]
        var watchedSizes: [String: Int64] = [:]
        var big: [BigItem] = []
        var installers: [(path: String, size: Int64)] = []
        var nodeModules: [(path: String, size: Int64)] = []
        var buildOutputs: [(path: String, size: Int64, freeable: Int64)] = []
        // Physical accounting: a hard-linked file is counted once, and data shared between APFS clones
        // (e.g. git worktrees copied with their build folders) is counted once. Without this, a folder of
        // clones can "add up" to more than the whole disk.
        var seenInodes = Set<UInt64>()
        var seenClones = Set<UInt64>()
        var oldDownloadsBytes: Int64 = 0, oldDownloadsCount = 0
        var stack: [OpenRange] = []
        var packageDepth = 0, nodeModulesDepth = 0, buildDepth = 0
        var currentTop = "", currentLibrary = ""
        var lastReport = Date.distantPast

        func addBig(_ item: BigItem) {
            big.append(item)
            if big.count > 400 { big.sort { $0.size > $1.size }; big.removeLast(big.count - 100) }
        }

        func closeRange(_ range: OpenRange) {
            switch range.kind {
            case .package:
                packageDepth -= 1
                if range.freeable >= threshold {
                    addBig(BigItem(path: range.path, size: range.freeable, modified: range.modified, isPackage: true))
                }
            case .nodeModules:
                nodeModulesDepth -= 1
                nodeModules.append((range.path, range.size))
            case .buildOutput:
                buildDepth -= 1
                buildOutputs.append((range.path, range.size, range.freeable))
            case .watched(let key):
                watchedSizes[key, default: 0] += range.freeable
            }
        }

        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isPackageKey, .isSymbolicLinkKey, .isVolumeKey,
                                      .linkCountKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .contentModificationDateKey]
        let keySet = Set(keys)
        guard let enumerator = fm.enumerator(at: URL(fileURLWithPath: home, isDirectory: true),
                                             includingPropertiesForKeys: keys, options: [],
                                             errorHandler: { _, _ in true }) else { return nil }

        while let object = enumerator.nextObject() {
            guard let url = object as? URL else { continue }
            itemCount += 1
            if itemCount & 0x3FF == 0, isCancelled { return nil }

            let path = url.path
            while let last = stack.last, !path.hasPrefix(last.prefix) { closeRange(stack.removeLast()) }
            guard let values = try? url.resourceValues(forKeys: keySet) else { continue }

            let level = enumerator.level
            if level == 1 { currentTop = url.lastPathComponent; currentLibrary = "" }
            else if level == 2, currentTop == "Library" { currentLibrary = url.lastPathComponent }

            if values.isDirectory == true {
                if values.isSymbolicLink == true { continue }
                if level <= 4, skip.contains(path) { enumerator.skipDescendants(); continue }
                if values.isVolume == true { enumerator.skipDescendants(); continue }  // a mounted disk, not this one
                let name = url.lastPathComponent
                if name.hasSuffix(".photoslibrary") { enumerator.skipDescendants(); continue }  // needs Photos permission

                if let key = watched[path] {
                    stack.append(OpenRange(path: path, prefix: path + "/", kind: .watched(key), modified: nil))
                } else if level == 3, currentTop == "Library", currentLibrary == "Caches", name.hasPrefix("com.apple.") {
                    stack.append(OpenRange(path: path, prefix: path + "/", kind: .watched("cachesApple"), modified: nil))
                }
                if values.isPackage == true, packageDepth == 0 {
                    packageDepth += 1
                    stack.append(OpenRange(path: path, prefix: path + "/", kind: .package, modified: values.contentModificationDate))
                }
                if name == "node_modules", nodeModulesDepth == 0 {
                    nodeModulesDepth += 1
                    stack.append(OpenRange(path: path, prefix: path + "/", kind: .nodeModules, modified: nil))
                }
                // Rust `target/` (next to Cargo.toml, or tagged CACHEDIR.TAG) and SwiftPM `.build/`: pure build output.
                if buildDepth == 0, name == "target" || name == ".build", Self.isBuildOutput(path, name: name) {
                    buildDepth += 1
                    stack.append(OpenRange(path: path, prefix: path + "/", kind: .buildOutput, modified: nil))
                }
                continue
            }

            guard values.isRegularFile == true else { continue }
            let allocated = Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
            var size = allocated        // physical bytes this file adds
            var freeable = allocated    // bytes deleting this file would give back
            if (values.linkCount ?? 1) > 1 {
                var info = stat()
                if lstat(path, &info) == 0, !seenInodes.insert(UInt64(info.st_ino)).inserted { size = 0; freeable = 0 }
            }
            // Clone lookups cost a syscall, so only for files big enough to matter.
            if size >= 128 * 1024, let clone = Self.cloneInfo(path), clone.privateBytes < allocated {
                freeable = clone.privateBytes
                size = clone.privateBytes + (seenClones.insert(clone.cloneID).inserted ? allocated - clone.privateBytes : 0)
            }
            fileCount += 1
            totalBytes += size
            topSizes[currentTop, default: 0] += size
            if currentTop == "Library", !currentLibrary.isEmpty { librarySizes[currentLibrary, default: 0] += size }
            for index in stack.indices {
                stack[index].size += size
                stack[index].freeable += freeable
            }

            if packageDepth == 0 {
                if freeable >= threshold {
                    addBig(BigItem(path: path, size: freeable, modified: values.contentModificationDate, isPackage: false))
                }
                // Installers in ~/Library (e.g. Homebrew's download cache) are already covered by "App caches".
                if freeable >= 1_000_000, currentTop != "Library", installerExtensions.contains(url.pathExtension.lowercased()) {
                    installers.append((path, freeable))
                }
            }
            if currentTop == "Downloads", let modified = values.contentModificationDate, modified < oldCutoff {
                oldDownloadsBytes += freeable
                oldDownloadsCount += 1
            }

            if fileCount & 0xFF == 0, Date().timeIntervalSince(lastReport) > 0.3 {
                lastReport = Date()
                progress(ScanProgress(files: fileCount, bytes: totalBytes,
                                      location: Fmt.path((path as NSString).deletingLastPathComponent)))
            }
        }
        while let range = stack.popLast() { closeRange(range) }
        if isCancelled { return nil }

        // Docker's VM disk lives in its (unsandboxed) container folder, which the walk skips.
        let dockerPath = home + "/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"
        var dockerSize: Int64 = 0
        if fm.fileExists(atPath: dockerPath),
           let values = try? URL(fileURLWithPath: dockerPath).resourceValues(forKeys: [.totalFileAllocatedSizeKey]) {
            dockerSize = Int64(values.totalFileAllocatedSize ?? 0)
            if dockerSize >= threshold { addBig(BigItem(path: dockerPath, size: dockerSize, modified: nil, isPackage: false)) }
        }

        progress(ScanProgress(files: fileCount, bytes: totalBytes, location: "Applications"))
        let apps = scanApplications(home: home)
        if isCancelled { return nil }

        // Final shaping
        big.sort { $0.size > $1.size }
        var topBig = Array(big.prefix(60))
        for index in topBig.indices { topBig[index].lastOpened = Self.lastUsedDate(topBig[index].path) }

        var reclaimables: [Reclaimable] = []
        for location in KnownLocation.all {
            var size = watchedSizes[location.key] ?? 0
            if location.key == "caches" { size -= watchedSizes["cachesApple"] ?? 0 }
            guard size >= 20_000_000 else { continue }
            reclaimables.append(Reclaimable(id: location.key, title: location.title, detail: location.detail,
                                            symbol: location.symbol, size: size,
                                            paths: [home + "/" + location.relativePath],
                                            action: location.action, safe: location.safe))
        }
        let installerBytes = installers.reduce(0) { $0 + $1.size }
        if installerBytes >= 50_000_000 {
            let sorted = installers.sorted { $0.size > $1.size }
            reclaimables.append(Reclaimable(
                id: "installers", title: "Installers & disk images",
                detail: "\(installers.count) .dmg/.pkg/.iso file\(installers.count == 1 ? "" : "s") you've most likely already installed.",
                symbol: "opticaldiscdrive", size: installerBytes, paths: sorted.map(\.path), action: .trashItems, safe: false))
        }
        if oldDownloadsBytes >= 200_000_000 {
            reclaimables.append(Reclaimable(
                id: "oldDownloads", title: "Old downloads",
                detail: "\(Fmt.count(oldDownloadsCount)) files in Downloads you haven't touched in 3+ months.",
                symbol: "arrow.down.circle", size: oldDownloadsBytes, paths: [home + "/Downloads"], action: .reveal, safe: false))
        }
        let nodeModulesBytes = nodeModules.reduce(0) { $0 + $1.size }
        if nodeModulesBytes >= 300_000_000 {
            let sorted = nodeModules.sorted { $0.size > $1.size }
            let biggest = sorted.prefix(3).map {
                "\((($0.path as NSString).deletingLastPathComponent as NSString).lastPathComponent) (\(Fmt.bytes($0.size)))"
            }.joined(separator: ", ")
            reclaimables.append(Reclaimable(
                id: "nodeModules", title: "node_modules folders",
                detail: "\(nodeModules.count) projects. Biggest: \(biggest). `npm install` brings them back.",
                symbol: "folder.badge.gearshape", size: nodeModulesBytes, paths: sorted.prefix(1).map(\.path), action: .reveal, safe: false))
        }
        let buildBytes = buildOutputs.reduce(0) { $0 + $1.size }
        if buildBytes >= 500_000_000 {
            let sorted = buildOutputs.sorted { $0.size > $1.size }
            let biggest = sorted.prefix(3).map {
                "\((($0.path as NSString).deletingLastPathComponent as NSString).lastPathComponent) (\(Fmt.bytes($0.size)))"
            }.joined(separator: ", ")
            reclaimables.append(Reclaimable(
                id: "buildOutputs", title: "Build folders",
                detail: "\(buildOutputs.count) Rust target/ or SwiftPM .build/ folder\(buildOutputs.count == 1 ? "" : "s"). Biggest: \(biggest). They come back on the next build; run `cargo clean` in projects you aren't working on.",
                symbol: "hammer.circle", size: buildBytes, paths: sorted.map(\.path), action: .reveal, safe: false))
        }
        if dockerSize >= 1_000_000_000 {
            reclaimables.append(Reclaimable(
                id: "docker", title: "Docker disk image",
                detail: "Holds your images, containers and volumes. `docker system prune -a` shrinks what's inside.",
                symbol: "shippingbox.fill", size: dockerSize, paths: [dockerPath], action: .reveal, safe: false))
        }
        reclaimables.sort { $0.size > $1.size }

        let folders = topSizes.map { FolderUsage(path: home + "/" + $0.key, name: $0.key, size: $0.value) }
            .sorted { $0.size > $1.size }
        let libraryFolders = librarySizes.map { FolderUsage(path: home + "/Library/" + $0.key, name: $0.key, size: $0.value) }
            .sorted { $0.size > $1.size }

        return StorageReport(
            scannedAt: Date(), duration: Date().timeIntervalSince(started), homeBytes: totalBytes, fileCount: fileCount,
            bigFiles: topBig, folders: Array(folders.prefix(14)), libraryFolders: Array(libraryFolders.prefix(10)),
            apps: Array(apps.sorted { $0.size > $1.size }.prefix(25)), appsBytes: apps.reduce(0) { $0 + $1.size },
            reclaimables: reclaimables)
    }

    /// Third-party apps only: Apple's built-in apps can't be removed anyway.
    private func scanApplications(home: String) -> [FolderUsage] {
        var results: [FolderUsage] = []
        let ownBundle = Bundle.main.bundlePath
        for directory in ["/Applications", home + "/Applications"] {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory) else { continue }
            for name in names where name.hasSuffix(".app") {
                if isCancelled { return results }
                let path = directory + "/" + name
                guard path != ownBundle else { continue }
                let info = NSDictionary(contentsOfFile: path + "/Contents/Info.plist")
                if let bundleID = info?["CFBundleIdentifier"] as? String, bundleID.hasPrefix("com.apple.") { continue }
                let size = Self.directorySize(path)
                guard size > 0 else { continue }
                results.append(FolderUsage(path: path, name: (name as NSString).deletingPathExtension,
                                           size: size, lastUsed: Self.lastUsedDate(path)))
            }
        }
        return results
    }

    static func directorySize(_ path: String) -> Int64 {
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey]
        guard let enumerator = FileManager.default.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: keys,
                                                              options: [], errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        let keySet = Set(keys)
        while let url = enumerator.nextObject() as? URL {
            guard let values = try? url.resourceValues(forKeys: keySet), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }

    static func isBuildOutput(_ path: String, name: String) -> Bool {
        let fm = FileManager.default
        let parent = (path as NSString).deletingLastPathComponent
        if name == ".build" { return fm.fileExists(atPath: parent + "/Package.swift") }
        return fm.fileExists(atPath: parent + "/Cargo.toml") || fm.fileExists(atPath: path + "/CACHEDIR.TAG")
    }

    /// APFS clone info for a file: bytes not shared with any clone, and the clone family it belongs to.
    /// Returns nil on non-APFS volumes or when the file isn't readable.
    static func cloneInfo(_ path: String) -> (privateBytes: Int64, cloneID: UInt64)? {
        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
        request.forkattr = attrgroup_t(ATTR_CMNEXT_PRIVATESIZE | ATTR_CMNEXT_CLONEID)
        var buffer = [UInt8](repeating: 0, count: 64)
        guard getattrlist(path, &request, &buffer, buffer.count, UInt32(FSOPT_NOFOLLOW | FSOPT_ATTR_CMN_EXTENDED)) == 0 else { return nil }
        return buffer.withUnsafeBytes { raw -> (Int64, UInt64)? in
            // Layout: u_int32 length, attribute_set_t returned, then requested attributes in bit order.
            let returned = raw.loadUnaligned(fromByteOffset: 4, as: attribute_set_t.self)
            let wanted = attrgroup_t(ATTR_CMNEXT_PRIVATESIZE | ATTR_CMNEXT_CLONEID)
            guard returned.forkattr & wanted == wanted else { return nil }
            let offset = 4 + MemoryLayout<attribute_set_t>.size
            return (raw.loadUnaligned(fromByteOffset: offset, as: Int64.self),
                    raw.loadUnaligned(fromByteOffset: offset + 8, as: UInt64.self))
        }
    }

    static func lastUsedDate(_ path: String) -> Date? {
        guard let item = MDItemCreate(kCFAllocatorDefault, path as CFString) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}
