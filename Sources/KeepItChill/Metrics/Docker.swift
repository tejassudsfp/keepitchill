import Darwin
import Foundation

struct ContainerUsage: Identifiable {
    let id: String
    let name: String
    let image: String
    let status: String          // "Up 3 hours"
    let project: String?        // docker compose project
    var cpu: Double = 0         // % of one core, like apps
    var memory: UInt64 = 0
    var memoryLimit: UInt64 = 0
    var ports: [Int] = []

    /// "postgres:16.6-alpine", without the content digest.
    var shortImage: String {
        String(image.split(separator: "@").first ?? Substring(image))
    }
}

struct DockerSnapshot {
    var containers: [ContainerUsage]
    var engine: String          // "Docker Desktop", "OrbStack", "Colima"…
}

/// Talks to the Docker engine over its local socket (Docker Desktop, OrbStack and Colima all provide one).
/// Nothing goes over the network.
enum DockerAPI {
    private static var candidates: [(path: String, engine: String)] {
        let home = NSHomeDirectory()
        return [("\(home)/.docker/run/docker.sock", "Docker Desktop"),
                ("\(home)/.orbstack/run/docker.sock", "OrbStack"),
                ("\(home)/.colima/default/docker.sock", "Colima"),
                ("/var/run/docker.sock", "Docker")]
    }

    static var socket: (path: String, engine: String)? {
        candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func request(_ method: String, _ path: String, timeout: Int = 3) -> (status: Int, body: Data)? {
        guard let socketPath = socket?.path else { return nil }
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: timeout, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8)
        guard pathBytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: pathBytes)
            raw[pathBytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { return nil }

        // HTTP/1.0 keeps it simple: no chunked encoding, and the engine closes the connection when done.
        let request = "\(method) \(path) HTTP/1.0\r\nHost: docker\r\nContent-Length: 0\r\n\r\n"
        let sent = request.withCString { send(fd, $0, strlen($0), 0) }
        guard sent > 0 else { return nil }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = recv(fd, &buffer, buffer.count, 0)
            if count <= 0 { break }
            data.append(buffer, count: count)
            if data.count > 8 * 1024 * 1024 { break }
        }
        guard let split = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let header = String(decoding: data[..<split.lowerBound], as: UTF8.self)
        let status = header.split(separator: " ").dropFirst().first.flatMap { Int($0) } ?? 0
        return (status, Data(data[split.upperBound...]))
    }

    static func json(_ path: String) -> Any? {
        guard let response = request("GET", path), response.status == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: response.body)
    }

    static func stop(_ id: String) -> Bool {
        guard let response = request("POST", "/containers/\(id)/stop", timeout: 20) else { return false }
        return response.status == 204 || response.status == 304
    }
}

/// Running containers with their CPU and memory, measured between our own samples.
final class DockerSampler: @unchecked Sendable {  // only ever driven by the sampler actor
    private var previous: [String: (usage: UInt64, time: TimeInterval)] = [:]

    func sample() -> DockerSnapshot? {
        guard let engine = DockerAPI.socket?.engine,
              let list = DockerAPI.json("/containers/json") as? [[String: Any]] else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        var next: [String: (usage: UInt64, time: TimeInterval)] = [:]
        var containers: [ContainerUsage] = []
        for item in list.prefix(40) {
            guard let id = item["Id"] as? String else { continue }
            let name = ((item["Names"] as? [String])?.first ?? String(id.prefix(12))).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let labels = item["Labels"] as? [String: String] ?? [:]
            var container = ContainerUsage(id: id, name: name, image: item["Image"] as? String ?? "",
                                           status: item["Status"] as? String ?? "",
                                           project: labels["com.docker.compose.project"])
            container.ports = Array(Set(((item["Ports"] as? [[String: Any]]) ?? []).compactMap { $0["PublicPort"] as? Int })).sorted()

            if let stats = DockerAPI.json("/containers/\(id)/stats?stream=false&one-shot=true") as? [String: Any] {
                let cpuStats = stats["cpu_stats"] as? [String: Any]
                let usage = ((cpuStats?["cpu_usage"] as? [String: Any])?["total_usage"] as? NSNumber)?.uint64Value ?? 0
                if let before = previous[id], usage >= before.usage, now > before.time {
                    container.cpu = Double(usage - before.usage) / 1e9 / (now - before.time) * 100
                }
                next[id] = (usage, now)
                let memory = stats["memory_stats"] as? [String: Any]
                let used = (memory?["usage"] as? NSNumber)?.uint64Value ?? 0
                let inner = memory?["stats"] as? [String: Any]
                let cache = ((inner?["inactive_file"] ?? inner?["cache"]) as? NSNumber)?.uint64Value ?? 0
                container.memory = used > cache ? used - cache : used
                container.memoryLimit = (memory?["limit"] as? NSNumber)?.uint64Value ?? 0
            }
            containers.append(container)
        }
        previous = next
        return DockerSnapshot(containers: containers.sorted { $0.cpu > $1.cpu }, engine: engine)
    }
}
