// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "KeepItChill",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "KeepItChill",
            path: "Sources/KeepItChill",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
                // Apple Intelligence (macOS 26+). Weak, so the app still launches on macOS 14 and 15.
                .unsafeFlags(["-Xlinker", "-weak_framework", "-Xlinker", "FoundationModels"]),
            ]
        ),
    ]
)
