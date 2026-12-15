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
            ]
        ),
    ]
)
