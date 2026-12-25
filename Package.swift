// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MeowID",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "MeowID"),
        .testTarget(name: "MeowIDTests", dependencies: ["MeowID"]),
    ]
)
