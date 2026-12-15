import Darwin
import Foundation

/// One app (all of its helper processes rolled up) or one standalone process.
struct AppUsage: Identifiable {
    let id: String
    let name: String
    let appPath: String?
    let executablePath: String
    var pids: [Int32] = []
    var ownPids: [Int32] = []
    var cpu: Double = 0            // % of one core, Activity Monitor style
    var memory: UInt64 = 0
    var energyW: Double = 0
    var hasEnergy = false
    var diskRead: Double = 0       // bytes/s, only measurable for your own processes
    var diskWrite: Double = 0
    /// The app that started this one (macOS's "responsible" app), when it's a different, real app. E.g. node <- Warp.
    var launchedBy: String?
    var launchedByName: String?
    /// When the oldest of its processes started.
    var startedAt: Date?
    var canQuit = false
    var isSystem = false
    var processCount: Int { pids.count }
}

/// A single process, for drilling into an app.
struct ProcessUsage: Identifiable {
    let pid: Int32
    let ppid: Int32
    let name: String
    let path: String
    let appID: String
    var cpu: Double
    var memory: UInt64
    var startedAt: Date
    var responsiblePID: Int32?
    var isOwn: Bool
    var id: Int32 { pid }
}

struct ProcessSnapshot {
    var apps: [AppUsage]
    var processes: [ProcessUsage]
    var pidToApp: [Int32: String]
    var selfCPU: Double
    var selfMemory: UInt64
}

struct NetRate: Equatable {
    var down: Double = 0
    var up: Double = 0
    var total: Double { down + up }
}

/// Uses `ps` (setuid, sees every process) for CPU time and names, and `proc_pid_rusage`
/// for the extra detail macOS only exposes for your own processes: real memory footprint and energy.
final class ProcessSampler {
    private struct Previous { var cpuTime: Double; var energy: UInt64; var diskRead: UInt64; var diskWrite: UInt64 }
    private struct Row {
        let pid: Int32; let ppid: Int32; let uid: UInt32; let rssKB: UInt64
        let cpuSeconds: Double; let elapsed: Double; let path: String
    }

    private var previous: [Int32: Previous] = [:]
    private var lastSample: TimeInterval = 0
    private var identityCache: [String: (name: String, appPath: String?)] = [:]
    private let myUID = getuid()
    private let myPID = getpid()
    private let myBundlePath = Bundle.main.bundlePath

    private static let friendlyNames = [
        "com.apple.WebKit.WebContent": "Web pages (WebKit)",
        "com.apple.WebKit.GPU": "WebKit GPU",
        "com.apple.WebKit.Networking": "WebKit Networking",
        "mds_stores": "Spotlight (mds_stores)",
        "mdworker_shared": "Spotlight worker",
        "deleted": "Storage cleanup (deleted)",
        "deleted_helper": "Storage cleanup helper",
    ]

    private static let protectedNames: Set<String> = [
        "loginwindow", "launchd", "WindowServer", "Dock", "Finder", "SystemUIServer",
        "ControlCenter", "NotificationCenter", "kernel_task", "KeepItChill",
    ]

    func sample() -> ProcessSnapshot? {
        guard let result = Shell.run("/bin/ps", ["-axo", "pid=,ppid=,uid=,rss=,time=,etime=,comm="]), result.status == 0 else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        let wallNow = Date()
        let elapsed = lastSample > 0 ? now - lastSample : 0
        lastSample = now
        if identityCache.count > 5000 { identityCache.removeAll() }

        var next: [Int32: Previous] = [:]
        var groups: [String: AppUsage] = [:]
        var pidToApp: [Int32: String] = [:]
        var processes: [ProcessUsage] = []
        var selfCPU = 0.0
        var selfMemory: UInt64 = 0

        for line in result.output.split(separator: "\n") {
            guard let row = Self.parse(line), row.path != "/bin/ps" else { continue }
            let own = row.uid == myUID
            var memory = row.rssKB * 1024
            var energy: UInt64?
            var diskRead: UInt64 = 0, diskWrite: UInt64 = 0
            if own, let usage = Self.rusage(row.pid) {
                memory = usage.ri_phys_footprint
                energy = usage.ri_energy_nj
                diskRead = usage.ri_diskio_bytesread
                diskWrite = usage.ri_diskio_byteswritten
            }

            var cpu = 0.0, watts = 0.0, readRate = 0.0, writeRate = 0.0
            if let prev = previous[row.pid], elapsed > 0 {
                cpu = max(0, row.cpuSeconds - prev.cpuTime) / elapsed * 100
                if let energy, energy >= prev.energy { watts = Double(energy - prev.energy) / 1e9 / elapsed }
                if diskRead >= prev.diskRead { readRate = Double(diskRead - prev.diskRead) / elapsed }
                if diskWrite >= prev.diskWrite { writeRate = Double(diskWrite - prev.diskWrite) / elapsed }
            }
            next[row.pid] = Previous(cpuTime: row.cpuSeconds, energy: energy ?? 0, diskRead: diskRead, diskWrite: diskWrite)

            let identity = identity(for: row.path)
            let key = identity.appPath ?? "proc:" + identity.name
            pidToApp[row.pid] = key
            var group = groups[key] ?? AppUsage(id: key, name: identity.name, appPath: identity.appPath, executablePath: row.path)
            group.pids.append(row.pid)
            if own { group.ownPids.append(row.pid) }
            group.cpu += cpu
            group.memory += memory
            group.diskRead += readRate
            group.diskWrite += writeRate
            if energy != nil { group.energyW += watts; group.hasEnergy = true }
            groups[key] = group
            let processName = Self.friendlyNames[(row.path as NSString).lastPathComponent] ?? (row.path as NSString).lastPathComponent
            let started = wallNow.addingTimeInterval(-row.elapsed)
            if group.startedAt.map({ started < $0 }) ?? true { groups[key]?.startedAt = started }
            let responsible = Responsibility.responsiblePID(row.pid)
            processes.append(ProcessUsage(pid: row.pid, ppid: row.ppid, name: processName, path: row.path, appID: key,
                                          cpu: cpu, memory: memory, startedAt: started,
                                          responsiblePID: responsible, isOwn: own))

            if row.pid == myPID { selfCPU = cpu; selfMemory = memory }
        }
        previous = next

        // Credit each app to the real app that launched it (node, claude, caffeinate... started from a terminal).
        var launcher: [String: String] = [:]
        for process in processes where launcher[process.appID] == nil {
            guard let responsible = process.responsiblePID, responsible != process.pid,
                  let owner = pidToApp[responsible], owner != process.appID,
                  groups[owner]?.appPath != nil else { continue }
            launcher[process.appID] = owner
        }

        let apps = groups.values.map { group -> AppUsage in
            var g = group
            if let owner = launcher[g.id] {
                g.launchedBy = owner
                g.launchedByName = groups[owner]?.name
            }
            let path = g.appPath ?? g.executablePath
            g.isSystem = g.ownPids.isEmpty || Self.isSystemPath(path)
            g.canQuit = !g.ownPids.isEmpty && !Self.isSystemPath(path)
                && !Self.protectedNames.contains(g.name) && g.appPath != myBundlePath
            return g
        }
        return ProcessSnapshot(apps: apps, processes: processes, pidToApp: pidToApp, selfCPU: selfCPU, selfMemory: selfMemory)
    }

    private func identity(for path: String) -> (name: String, appPath: String?) {
        if let cached = identityCache[path] { return cached }
        let result: (String, String?)
        if let range = path.range(of: ".app/") {
            let appPath = String(path[..<range.lowerBound]) + ".app"
            result = (((appPath as NSString).lastPathComponent as NSString).deletingPathExtension, appPath)
        } else {
            let base = (path as NSString).lastPathComponent
            result = (Self.friendlyNames[base] ?? base, nil)
        }
        identityCache[path] = result
        return result
    }

    static func isSystemPath(_ path: String) -> Bool {
        if path.hasPrefix("/usr/local/") { return false }
        return ["/System/", "/usr/", "/bin/", "/sbin/", "/Library/Apple/", "/private/"].contains { path.hasPrefix($0) }
    }

    private static func parse(_ line: Substring) -> Row? {
        var fields: [Substring] = []
        var rest = line[...]
        for _ in 0..<6 {
            rest = rest.drop(while: { $0 == " " })
            guard let space = rest.firstIndex(of: " ") else { return nil }
            fields.append(rest[..<space])
            rest = rest[space...]
        }
        let path = rest.drop(while: { $0 == " " })
        guard !path.isEmpty, let pid = Int32(fields[0]), let ppid = Int32(fields[1]), let uid = UInt32(fields[2]),
              let rss = UInt64(fields[3]) else { return nil }
        return Row(pid: pid, ppid: ppid, uid: uid, rssKB: rss, cpuSeconds: parseCPUTime(fields[4]),
                   elapsed: parseCPUTime(fields[5]), path: String(path))
    }

    /// `ps` times (`time`, `etime`) are `[dd-][hh:]mm:ss[.cc]`.
    private static func parseCPUTime(_ text: Substring) -> Double {
        var days = 0.0
        var rest = text
        if let dash = text.firstIndex(of: "-") {
            days = Double(text[..<dash]) ?? 0
            rest = text[text.index(after: dash)...]
        }
        return days * 86_400 + rest.split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
    }

    private static func rusage(_ pid: Int32) -> rusage_info_v6? {
        var info = rusage_info_v6()
        let status = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
        }
        return status == 0 ? info : nil
    }
}

/// Per-process network throughput via `nettop`. Each run takes ~5s of wall time (but almost no CPU),
/// so this only runs while the popover is open.
final class NetTopSampler: @unchecked Sendable {  // only ever driven by one loop at a time
    private var previous: [Int32: (down: UInt64, up: UInt64)] = [:]
    private var lastTime: TimeInterval = 0

    /// Returns nil on the first (baseline) run.
    func sample() -> [Int32: NetRate]? {
        guard let result = Shell.run("/usr/bin/nettop", ["-P", "-L", "1", "-x", "-J", "bytes_in,bytes_out"]),
              result.status == 0 else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        var current: [Int32: (down: UInt64, up: UInt64)] = [:]
        for line in result.output.split(separator: "\n") {
            let parts = line.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count >= 3, let dot = parts[0].lastIndex(of: "."),
                  let pid = Int32(parts[0][parts[0].index(after: dot)...]),
                  let down = UInt64(parts[1]), let up = UInt64(parts[2]) else { continue }
            current[pid] = (down, up)
        }
        defer { previous = current; lastTime = now }
        let elapsed = now - lastTime
        guard lastTime > 0, elapsed > 0, elapsed < 20 else { return nil }

        var rates: [Int32: NetRate] = [:]
        for (pid, cur) in current {
            guard let prev = previous[pid] else { continue }
            let down = cur.down >= prev.down ? cur.down - prev.down : 0
            let up = cur.up >= prev.up ? cur.up - prev.up : 0
            if down > 0 || up > 0 { rates[pid] = NetRate(down: Double(down) / elapsed, up: Double(up) / elapsed) }
        }
        return rates
    }
}

// MARK: - Aggregate sampler

struct SampleResult {
    var cpu: CPUSnapshot
    var memory: MemorySnapshot
    var disk: DiskSnapshot
    var network: NetworkSnapshot
    var gpu: Double?
    var gpuClients: [Int32: Double]?
    var power: PowerSnapshot?
    var awake: [AwakeReason]?
    var processes: ProcessSnapshot?
    var ports: [Int32: [ListeningPort]]?
}

/// All sampling happens here, off the main thread. Cheap counters every tick; processes and power less often.
actor MetricsSampler {
    private let cpu = CPUSampler()
    private let memory = MemorySampler()
    private let disk = DiskSampler()
    private let network = NetworkSampler()
    private let power = PowerSampler()
    private let processes = ProcessSampler()
    private let gpuClients = GPUClientSampler()

    /// `includeGPUClients` reads which apps use the GPU; cheap (about a millisecond), but only needed on screen.
    /// `includeDetails` adds listening ports: only needed while the window is open.
    func sample(includeProcesses: Bool, includePower: Bool, includeGPUClients: Bool = false,
                includeDetails: Bool = false) -> SampleResult {
        SampleResult(
            cpu: cpu.sample(),
            memory: memory.sample(),
            disk: disk.sample(),
            network: network.sample(),
            gpu: GPUSampler.utilization(),
            gpuClients: includeGPUClients ? gpuClients.sample() : nil,
            power: includePower ? power.sample() : nil,
            awake: includePower ? AwakeSampler.sample() : nil,
            processes: includeProcesses ? processes.sample() : nil,
            ports: includeDetails ? ListeningPorts.sample() : nil
        )
    }

    func invalidateDiskCache() { disk.invalidate() }
}
