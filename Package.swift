// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Dockit",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Looks for new versions and installs them.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .target(name: "DockitCore"),
        .executableTarget(name: "DockHelper"),
        .target(name: "DockPopup"),
        .executableTarget(name: "DockGroup", dependencies: ["DockPopup"]),
        .executableTarget(
            name: "Dockit", dependencies: ["DockitCore", "DockPopup", .product(name: "Sparkle", package: "Sparkle")]
        ),
        .testTarget(name: "DockPopupTests", dependencies: ["DockPopup"]),
        .testTarget(name: "DockitCoreTests", dependencies: ["DockitCore"]),
        .testTarget(name: "DockitTests", dependencies: ["Dockit", "DockitCore", "DockPopup"]),
    ]
)
