// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Obox",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "OboxDriver", resources: [.copy("Web")]),
        .testTarget(name: "OboxDriverTests", dependencies: ["OboxDriver"])
    ]
)
