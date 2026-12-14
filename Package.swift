// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BarPup",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "BarPup"),
        .testTarget(name: "BarPupTests", dependencies: ["BarPup"])
    ]
)
