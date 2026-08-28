// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Ouchly",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "Ouchly",
            path: "Sources/Ouchly"
        ),
        // Root helper: reads the accelerometer (visible to root only on
        // Apple Silicon) and streams impact events to the app over stdout.
        .executableTarget(
            name: "OuchlySensord",
            path: "Sources/OuchlySensord"
        )
    ]
)
