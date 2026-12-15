import Darwin
import Foundation
import IOKit
import IOKit.ps

// MARK: - CPU

struct CPUSnapshot {
    var total: Double = 0      // 0...1 across all cores
    var user: Double = 0
    var system: Double = 0
    var perCore: [Double] = []
    var load1: Double = 0
    var load5: Double = 0
    var load15: Double = 0
}

final class CPUSampler {
    private let host = mach_host_self()
    private var previous: [[UInt32]] = []

    func sample() -> CPUSnapshot {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return CPUSnapshot() }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }

        var current: [[UInt32]] = []
        current.reserveCapacity(Int(cpuCount))
        for core in 0..<Int(cpuCount) {
            let base = Int(CPU_STATE_MAX) * core
            current.append([
                UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]),
                UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]),
                UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]),
                UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]),
            ])
        }
        defer { previous = current }

        var snapshot = CPUSnapshot()
        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) == 3 {
            snapshot.load1 = loads[0]
            snapshot.load5 = loads[1]
            snapshot.load15 = loads[2]
        }
        guard previous.count == current.count else { return snapshot }

        var totalUser = 0.0, totalSystem = 0.0, totalAll = 0.0
        for (now, before) in zip(current, previous) {
            let user = Double(now[0] &- before[0]) + Double(now[3] &- before[3])
            let system = Double(now[1] &- before[1])
            let idle = Double(now[2] &- before[2])
            let all = user + system + idle
            snapshot.perCore.append(all > 0 ? (user + system) / all : 0)
            totalUser += user; totalSystem += system; totalAll += all
        }
        if totalAll > 0 {
            snapshot.user = totalUser / totalAll
            snapshot.system = totalSystem / totalAll
            snapshot.total = (totalUser + totalSystem) / totalAll
        }
        return snapshot
    }
}

// MARK: - Memory

enum MemoryPressure: Int {
    case normal = 1, warning = 2, critical = 4
}

struct MemorySnapshot {
    var total: UInt64 = 0
    var app: UInt64 = 0
    var wired: UInt64 = 0
    var compressed: UInt64 = 0
    var cached: UInt64 = 0
    var swapUsed: UInt64 = 0
    var swapTotal: UInt64 = 0
    var pressure: MemoryPressure = .normal
    var used: UInt64 { app + wired + compressed }
    /// Neither used nor holding cached files.
    var free: UInt64 { total > used + cached ? total - used - cached : 0 }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

final class MemorySampler {
    private let host = mach_host_self()
    private let total = UInt64(Sysctl.int("hw.memsize") ?? 0)
    private let pageSize = UInt64(vm_kernel_page_size)

    func sample() -> MemorySnapshot {
        var s = MemorySnapshot(total: total)
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        if kr == KERN_SUCCESS {
            // Same breakdown Activity Monitor uses.
            let internalPages = UInt64(stats.internal_page_count)
            let purgeable = UInt64(stats.purgeable_count)
            s.app = (internalPages - min(purgeable, internalPages)) * pageSize
            s.wired = UInt64(stats.wire_count) * pageSize
            s.compressed = UInt64(stats.compressor_page_count) * pageSize
            s.cached = (UInt64(stats.external_page_count) + purgeable) * pageSize
        }

        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 {
            s.swapUsed = swap.xsu_used
            s.swapTotal = swap.xsu_total
        }
        s.pressure = MemoryPressure(rawValue: Sysctl.int("kern.memorystatus_vm_pressure_level") ?? 1) ?? .normal
        return s
    }
}

// MARK: - Disk

struct DiskSnapshot {
    var volumeName = "Macintosh HD"
    var total: Int64 = 0
    var available: Int64 = 0          // includes purgeable space, like Finder
    var readRate: Double = 0
    var writeRate: Double = 0
    var used: Int64 { max(0, total - available) }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
    var freeFraction: Double { total > 0 ? Double(available) / Double(total) : 1 }
}

final class DiskSampler {
    private var lastCounters: (read: UInt64, write: UInt64, time: TimeInterval)?
    private var volume: (name: String, total: Int64, available: Int64)?
    private var volumeCheckedAt: TimeInterval = 0

    func invalidate() { volumeCheckedAt = 0 }

    func sample() -> DiskSnapshot {
        let now = ProcessInfo.processInfo.systemUptime
        if volume == nil || now - volumeCheckedAt > 30 {
            volumeCheckedAt = now
            let keys: Set<URLResourceKey> = [.volumeLocalizedNameKey, .volumeTotalCapacityKey,
                                             .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
            if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys) {
                volume = (v.volumeLocalizedName ?? "Macintosh HD",
                          Int64(v.volumeTotalCapacity ?? 0),
                          v.volumeAvailableCapacityForImportantUsage ?? Int64(v.volumeAvailableCapacity ?? 0))
            }
        }

        var s = DiskSnapshot()
        if let volume {
            s.volumeName = volume.name
            s.total = volume.total
            s.available = volume.available
        }

        let (read, write) = Self.ioCounters()
        if let last = lastCounters, now > last.time {
            let dt = now - last.time
            s.readRate = read >= last.read ? Double(read - last.read) / dt : 0
            s.writeRate = write >= last.write ? Double(write - last.write) / dt : 0
        }
        lastCounters = (read, write, now)
        return s
    }

    private static func ioCounters() -> (UInt64, UInt64) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS
        else { return (0, 0) }
        defer { IOObjectRelease(iterator) }
        var read: UInt64 = 0, write: UInt64 = 0
        var service = IOIteratorNext(iterator)
        while service != 0 {
            if let stats = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] {
                read += (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                write += (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return (read, write)
    }
}

// MARK: - Network

struct NetworkSnapshot {
    var downRate: Double = 0
    var upRate: Double = 0
    var totalDown: UInt64 = 0
    var totalUp: UInt64 = 0
}

final class NetworkSampler {
    private var last: (down: UInt64, up: UInt64, time: TimeInterval)?

    func sample() -> NetworkSnapshot {
        let (down, up) = Self.counters()
        let now = ProcessInfo.processInfo.systemUptime
        var s = NetworkSnapshot(totalDown: down, totalUp: up)
        if let last, now > last.time {
            let dt = now - last.time
            s.downRate = down >= last.down ? Double(down - last.down) / dt : 0
            s.upRate = up >= last.up ? Double(up - last.up) / dt : 0
        }
        last = (down, up, now)
        return s
    }

    /// 64-bit byte counters for physical interfaces (en*). VPN tunnels are skipped so traffic isn't counted twice.
    private static func counters() -> (UInt64, UInt64) {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return (0, 0) }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, u_int(mib.count), &buffer, &length, nil, 0) == 0 else { return (0, 0) }

        var down: UInt64 = 0, up: UInt64 = 0
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let messageLength = Int(header.ifm_msglen)
                guard messageLength > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let msg = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if msg.ifm_flags & IFF_LOOPBACK == 0 {
                        var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                        if if_indextoname(UInt32(msg.ifm_index), &name) != nil, String(cString: name).hasPrefix("en") {
                            down += msg.ifm_data.ifi_ibytes
                            up += msg.ifm_data.ifi_obytes
                        }
                    }
                }
                offset += messageLength
            }
        }
        return (down, up)
    }
}

// MARK: - GPU

enum GPUSampler {
    static func utilization() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        var service = IOIteratorNext(iterator)
        while service != 0 {
            if let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
               let value = (stats["Device Utilization %"] as? NSNumber)?.doubleValue {
                best = max(best ?? 0, value / 100)
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return best
    }
}

/// Per-process GPU time, from the accumulated GPU time Apple silicon's driver keeps for each of its clients
/// (the same numbers `ioreg` shows). Returns the share of the GPU each process used since the last call.
/// Intel and AMD GPUs don't publish this, so there it returns an empty result.
final class GPUClientSampler {
    private var previous: [Int32: UInt64] = [:]
    private var lastTime: TimeInterval = 0

    /// Returns nil on the first (baseline) run, or when the previous run is too old to compare against.
    func sample() -> [Int32: Double]? {
        let current = Self.read()
        let now = ProcessInfo.processInfo.systemUptime
        defer { previous = current; lastTime = now }
        let elapsed = now - lastTime
        guard lastTime > 0, elapsed > 0.2, elapsed < 30 else { return nil }
        var shares: [Int32: Double] = [:]
        for (pid, time) in current {
            guard let before = previous[pid], time > before else { continue }
            shares[pid] = Double(time - before) / 1e9 / elapsed
        }
        return shares
    }

    private static func read() -> [Int32: UInt64] {
        var result: [Int32: UInt64] = [:]
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS
        else { return result }
        defer { IOObjectRelease(iterator) }
        var accelerator = IOIteratorNext(iterator)
        while accelerator != 0 {
            var children: io_iterator_t = 0
            if IORegistryEntryGetChildIterator(accelerator, kIOServicePlane, &children) == KERN_SUCCESS {
                var child = IOIteratorNext(children)
                while child != 0 {
                    if let pid = clientPID(child), let usage = property(child, "AppUsage") as? [[String: Any]] {
                        let time = usage.reduce(UInt64(0)) { $0 + ((($1["accumulatedGPUTime"] as? NSNumber)?.uint64Value) ?? 0) }
                        result[pid, default: 0] += time
                    }
                    IOObjectRelease(child)
                    child = IOIteratorNext(children)
                }
                IOObjectRelease(children)
            }
            IOObjectRelease(accelerator)
            accelerator = IOIteratorNext(iterator)
        }
        return result
    }

    /// "pid 123, WindowServer" -> 123
    private static func clientPID(_ entry: io_registry_entry_t) -> Int32? {
        guard let creator = property(entry, "IOUserClientCreator") as? String, creator.hasPrefix("pid ") else { return nil }
        return Int32(creator.dropFirst(4).prefix { $0.isNumber })
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}

// MARK: - Power, battery & thermals

struct PowerSnapshot {
    var hasBattery = false
    var percent = 100
    var isCharging = false
    var onAC = true
    var minutesRemaining: Int?
    var cycleCount: Int?
    var health: Double?            // 0...1 of design capacity
    var systemWatts: Double?       // whole-machine power draw
    var adapterWatts: Int?
    var thermal: ProcessInfo.ThermalState = .nominal
    var lowPowerMode = false
}

final class PowerSampler {
    func sample() -> PowerSnapshot {
        var s = PowerSnapshot()
        s.thermal = ProcessInfo.processInfo.thermalState
        s.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for source in sources {
                guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                      (desc["Type"] as? String) == "InternalBattery" else { continue }
                s.hasBattery = true
                let current = desc["Current Capacity"] as? Int ?? 0
                let max = desc["Max Capacity"] as? Int ?? 100
                s.percent = max > 0 ? Int((Double(current) / Double(max) * 100).rounded()) : current
                s.isCharging = desc["Is Charging"] as? Bool ?? false
                s.onAC = (desc["Power Source State"] as? String) == "AC Power"
                let toEmpty = desc["Time to Empty"] as? Int ?? -1
                let toFull = desc["Time to Full Charge"] as? Int ?? -1
                if s.isCharging, toFull > 0 { s.minutesRemaining = toFull }
                else if !s.onAC, toEmpty > 0 { s.minutesRemaining = toEmpty }
            }
        }

        let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard battery != 0 else { return s }
        defer { IOObjectRelease(battery) }

        func value(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(battery, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }

        s.cycleCount = (value("CycleCount") as? NSNumber)?.intValue
        let data = value("BatteryData") as? [String: Any] ?? [:]
        let rawMax = (data["AppleRawMaxCapacity"] as? NSNumber ?? value("AppleRawMaxCapacity") as? NSNumber)?.doubleValue
        let design = (data["DesignCapacity"] as? NSNumber ?? value("DesignCapacity") as? NSNumber)?.doubleValue
        if let rawMax, let design, design > 0 { s.health = min(1, rawMax / design) }

        if let telemetry = value("PowerTelemetryData") as? [String: Any],
           let load = (telemetry["SystemLoad"] as? NSNumber)?.doubleValue, load > 0 {
            s.systemWatts = load / 1000
        } else if let mv = (value("Voltage") as? NSNumber)?.doubleValue,
                  let ma = (value("InstantAmperage") as? NSNumber)?.int64Value, ma < 0 {
            s.systemWatts = mv * Double(-ma) / 1_000_000
        }
        if let adapter = value("AdapterDetails") as? [String: Any], let watts = (adapter["Watts"] as? NSNumber)?.intValue, watts > 0 {
            s.adapterWatts = watts
        }
        return s
    }
}
