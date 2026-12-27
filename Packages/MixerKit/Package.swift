// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "MixerKit",
    platforms: [.macOS("14.2")],
    products: [.library(name: "MixerKit", targets: ["MixerKit"])],
    targets: [
        .target(name: "Render"),
        .target(name: "LocalPeer"),
        .target(name: "MixerKit", dependencies: ["Render", "LocalPeer"]),
        .testTarget(name: "MixerKitTests", dependencies: ["MixerKit", "Render", "LocalPeer"])
    ]
)
