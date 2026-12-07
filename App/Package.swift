// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CzechCards",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "CzechCards",
            path: "Sources/CzechCards",
            linkerSettings: [.linkedLibrary("sqlite3")]
        )
    ]
)
