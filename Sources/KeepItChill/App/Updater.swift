import Foundation

struct AvailableUpdate: Equatable {
    let version: String
    let url: URL
}

/// Asks GitHub for the latest release. Only ever runs when update checks are turned on, or you click Check now:
/// the request carries nothing but the app's version in its User-Agent.
enum UpdateChecker {
    static let latestRelease = URL(string: "https://api.github.com/repos/tejassudsfp/keepitchill/releases/latest")!
    static let releasesPage = URL(string: "https://github.com/tejassudsfp/keepitchill/releases/latest")!

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static func check() async throws -> AvailableUpdate? {
        var request = URLRequest(url: latestRelease, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("KeepItChill/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String else { throw URLError(.badServerResponse) }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard isNewer(version, than: currentVersion) else { return nil }
        let url = (json["html_url"] as? String).flatMap(URL.init(string:)) ?? releasesPage
        return AvailableUpdate(version: version, url: url)
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let b = current.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0, y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }
}
