// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SideHop",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "BTHIDKit")],
    targets: [
        .target(name: "SideHopCore", dependencies: ["BTHIDKit"], path: "SideHop/Core"),
        .testTarget(name: "SideHopTests", dependencies: ["SideHopCore"], path: "Tests")
    ]
)
