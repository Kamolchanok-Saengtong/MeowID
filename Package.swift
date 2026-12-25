// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FacePeek",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "FacePeek"),
        .testTarget(name: "FacePeekTests", dependencies: ["FacePeek"]),
    ]
)
