import Darwin
import Foundation
import IOKit.pwr_mgt

/// macOS tracks a "responsible" process for everything: the app a user would blame. Processes started
/// from a terminal (node, claude, caffeinate…) are the terminal app's responsibility, helpers are their app's.
/// The call is private API, used the same way by Activity Monitor-style tools, so it's looked up at runtime.
enum Responsibility {
    private typealias Function = @convention(c) (pid_t) -> pid_t
    private static let function: Function? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        else { return nil }
        return unsafeBitCast(symbol, to: Function.self)
    }()

    static func responsiblePID(_ pid: Int32) -> Int32? {
        guard let function else { return nil }
        let result = function(pid)
        return result > 0 ? result : nil
    }
}

enum ProcessInspector {
    /// The full command line of one of your processes (macOS doesn't share other users').
    /// Values that look like secrets are masked, since this is shown on screen.
    static func commandLine(_ pid: Int32) -> String? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        let argc = Int(buffer.withUnsafeBytes { $0.load(as: Int32.self) })
        var index = MemoryLayout<Int32>.size
        while index < size, buffer[index] != 0 { index += 1 }      // the executable path
        while index < size, buffer[index] == 0 { index += 1 }      // padding
        var arguments: [String] = []
        var start = index
        while index < size, arguments.count < argc {
            if buffer[index] == 0 {
                arguments.append(String(decoding: buffer[start..<index], as: UTF8.self))
                start = index + 1
            }
            index += 1
        }
        guard !arguments.isEmpty else { return nil }
        return redact(arguments.joined(separator: " "))
    }

    private static let secretPattern = try? NSRegularExpression(
        pattern: #"(?i)((?:token|secret|password|passwd|apikey|api[-_]key|auth|key)[^=\s]*[=:\s]\s*)("[^"]*"|'[^']*'|\S+)"#)

    static func redact(_ text: String) -> String {
        guard let secretPattern else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return secretPattern.stringByReplacingMatches(in: text, range: range, withTemplate: "$1•••")
    }
}

// MARK: - Listening ports

struct ListeningPort: Hashable {
    let port: Int
    /// "*" when reachable from other devices, otherwise a local address like 127.0.0.1.
    let address: String
    var isLocalOnly: Bool { address != "*" && address != "0.0.0.0" && address != "::" }
}

enum ListeningPorts {
    /// TCP ports your processes are listening on (dev servers, databases…), by pid. About 40 ms.
    static func sample() -> [Int32: [ListeningPort]] {
        guard let result = Shell.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpn"]) else { return [:] }
        var byPID: [Int32: [Int: String]] = [:]
        var current: Int32?
        for line in result.output.split(separator: "\n") {
            if line.hasPrefix("p") {
                current = Int32(line.dropFirst())
            } else if line.hasPrefix("n"), let pid = current {
                let name = line.dropFirst()
                guard let colon = name.lastIndex(of: ":"), let port = Int(name[name.index(after: colon)...]) else { continue }
                let host = String(name[..<colon]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                // The same port on IPv4 and IPv6: keep the most open address.
                let existing = byPID[pid]?[port]
                if existing == nil || host == "*" { byPID[pid, default: [:]][port] = host }
            }
        }
        return byPID.mapValues { ports in
            ports.map { ListeningPort(port: $0.key, address: $0.value) }.sorted { $0.port < $1.port }
        }
    }
}

// MARK: - What keeps the Mac awake

struct AwakeReason: Identifiable {
    let pid: Int32
    let processName: String
    var reason: String
    var preventsSystemSleep = false
    var preventsDisplaySleep = false
    var since: Date?
    var responsiblePID: Int32?
    /// Audio playing or a call: expected, not worth flagging.
    var isExpected: Bool { processName == "coreaudiod" }
    var id: Int32 { pid }
}

enum AwakeSampler {
    private static let systemTypes: Set<String> = ["PreventUserIdleSystemSleep", "PreventSystemSleep", "NoIdleSleepAssertion"]
    private static let displayTypes: Set<String> = ["PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"]

    /// Power assertions: the requests apps make to keep the Mac (or its display) from sleeping.
    static func sample() -> [AwakeReason] {
        var dictionary: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&dictionary) == kIOReturnSuccess,
              let byPID = dictionary?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [] }
        var result: [Int32: AwakeReason] = [:]
        let now = Date()
        for (number, assertions) in byPID {
            let pid = number.int32Value
            let name = processName(pid)
            // powerd keeps the Mac awake while the display is on: that's just macOS working normally.
            if name == "powerd" { continue }
            for assertion in assertions {
                guard let type = assertion["AssertType"] as? String else { continue }
                let system = systemTypes.contains(type), display = displayTypes.contains(type)
                guard system || display else { continue }
                // Brief ones are apps finishing a task (saving, syncing): normal, and gone in a moment.
                let since = assertion["AssertStartWhen"] as? Date
                if name != "caffeinate", let since, now.timeIntervalSince(since) < 60 { continue }
                var entry = result[pid] ?? AwakeReason(pid: pid, processName: name,
                                                       reason: describe(name, assertion["AssertName"] as? String),
                                                       responsiblePID: Responsibility.responsiblePID(pid))
                entry.preventsSystemSleep = entry.preventsSystemSleep || system
                entry.preventsDisplaySleep = entry.preventsDisplaySleep || display
                if let since, since < (entry.since ?? .distantFuture) { entry.since = since }
                result[pid] = entry
            }
        }
        return result.values.sorted { ($0.since ?? .distantFuture) < ($1.since ?? .distantFuture) }
    }

    private static func describe(_ process: String, _ name: String?) -> String {
        switch process {
        case "caffeinate": return "Started with the caffeinate command"
        case "coreaudiod": return "Audio is playing, or the microphone is in use"
        case "runningboardd":
            // Held for an app, named like "anon<Mail>(501)…: Finish Task".
            if let name, let open = name.firstIndex(of: "<"), let close = name.firstIndex(of: ">"), open < close {
                return "Finishing a task for \(name[name.index(after: open)..<close])"
            }
            return "Finishing a task for an app"
        default:
            guard let name, !name.isEmpty else { return "Asked macOS not to sleep" }
            return name
        }
    }

    static func processName(_ pid: Int32) -> String {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return "pid \(pid)" }
        return (String(cString: buffer) as NSString).lastPathComponent
    }
}
