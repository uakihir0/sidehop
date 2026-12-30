// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SideHop",
    platforms: [.macOS("26.0")],
    dependencies: [.package(path: "BTHIDKit")],
    targets: [
        .target(name: "SideHopCore", dependencies: ["BTHIDKit"], path: "SideHop", exclude: ["App", "PrivacyInfo.xcprivacy"], sources: ["Core", "Platform"]),
        .testTarget(name: "SideHopTests", dependencies: ["SideHopCore"], path: "Tests")
    ]
)
