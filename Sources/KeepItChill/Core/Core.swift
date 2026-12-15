import Darwin
import Foundation

// MARK: - sysctl helpers

enum Sysctl {
    static func int(_ name: String) -> Int? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        if size == MemoryLayout<Int32>.size { return Int(Int32(truncatingIfNeeded: value)) }
        return Int(value)
    }

    static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    static var bootTime: Date? {
        var tv = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &tv, &size, nil, 0) == 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(tv.tv_sec) + TimeInterval(tv.tv_usec) / 1_000_000)
    }
}

// MARK: - Running helper tools

enum Shell {
    struct Result {
        let status: Int32
        let output: String
    }

    /// Runs a tool and returns its stdout. Blocking: never call on the main thread.
    static func run(_ launchPath: String, _ arguments: [String]) -> Result? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Result(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }
}

// MARK: - Machine

struct MachineInfo {
    let chip: String
    let memory: UInt64
    let performanceCores: Int
    let efficiencyCores: Int
    let osVersion: String

    static let current = MachineInfo(
        chip: Sysctl.string("machdep.cpu.brand_string") ?? "Mac",
        memory: UInt64(Sysctl.int("hw.memsize") ?? 0),
        performanceCores: Sysctl.int("hw.perflevel0.logicalcpu") ?? 0,
        efficiencyCores: Sysctl.int("hw.perflevel1.logicalcpu") ?? 0,
        osVersion: {
            let v = ProcessInfo.processInfo.operatingSystemVersion
            return "macOS \(v.majorVersion).\(v.minorVersion)"
        }()
    )
}

// MARK: - Formatting

enum Fmt {
    private static let fileFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowsNonnumericFormatting = false
        return f
    }()

    private static let memoryFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .memory
        f.allowsNonnumericFormatting = false
        return f
    }()

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    static func bytes(_ value: Int64) -> String { fileFormatter.string(fromByteCount: max(0, value)) }
    static func bytes(_ value: UInt64) -> String { bytes(Int64(clamping: value)) }
    static func memory(_ value: UInt64) -> String { memoryFormatter.string(fromByteCount: Int64(clamping: value)) }

    static func rate(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond >= 1 else { return "0 KB/s" }
        return fileFormatter.string(fromByteCount: Int64(bytesPerSecond)) + "/s"
    }

    static func percent(_ fraction: Double) -> String { "\(Int((fraction * 100).rounded()))%" }

    /// CPU as Activity Monitor shows it: 100% = one full core.
    static func cpu(_ percentOfCore: Double) -> String {
        percentOfCore < 10 ? String(format: "%.1f%%", percentOfCore) : "\(Int(percentOfCore.rounded()))%"
    }

    static func watts(_ w: Double) -> String {
        w < 10 ? String(format: "%.1f W", w) : "\(Int(w.rounded())) W"
    }

    static func minutes(_ m: Int) -> String {
        m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m) min"
    }

    static func ago(_ date: Date) -> String {
        if abs(date.timeIntervalSinceNow) < 60 { return "just now" }
        return relativeFormatter.localizedString(for: date, relativeTo: Date())
    }

    static func duration(_ interval: TimeInterval) -> String {
        let minutes = Int(interval / 60)
        let days = minutes / 1440, hours = (minutes % 1440) / 60, mins = minutes % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(mins)m" }
        return "\(mins)m"
    }

    static func path(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }

    static func count(_ n: Int) -> String { NumberFormatter.localizedString(from: NSNumber(value: n), number: .decimal) }
}

extension ProcessInfo.ThermalState {
    var label: String {
        switch self {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious (throttling)"
        case .critical: "critical (throttling)"
        @unknown default: "unknown"
        }
    }
}

extension Collection where Element == Double {
    var average: Double { isEmpty ? 0 : reduce(0, +) / Double(count) }
}
