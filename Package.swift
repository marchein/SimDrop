// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "SimDrop",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "SimDrop", path: "Sources/SimDrop")
    ]
)
