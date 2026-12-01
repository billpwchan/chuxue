// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Chuxue",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Chuxue", path: "Sources/Chuxue")
    ]
)
