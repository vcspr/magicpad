// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MagicPad",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CMultitouch"),
        .target(name: "MagicPadCore"),
        .executableTarget(
            name: "MagicPad",
            dependencies: ["CMultitouch", "MagicPadCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]  // C callbacks and a shared engine; v6 checks add noise here
        ),
        .testTarget(name: "MagicPadCoreTests", dependencies: ["MagicPadCore"]),
    ]
)
