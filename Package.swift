// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "DockSorter",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Looks for new versions and installs them.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .target(name: "DockSorterCore"),
        .executableTarget(name: "DockHelper"),
        .target(name: "DockPopup"),
        .executableTarget(name: "DockGroup", dependencies: ["DockPopup"]),
        .executableTarget(
            name: "DockSorter", dependencies: ["DockSorterCore", "DockPopup", .product(name: "Sparkle", package: "Sparkle")]
        ),
        .testTarget(name: "DockPopupTests", dependencies: ["DockPopup"]),
        .testTarget(name: "DockSorterCoreTests", dependencies: ["DockSorterCore"]),
        .testTarget(name: "DockSorterTests", dependencies: ["DockSorter", "DockSorterCore", "DockPopup"]),
    ]
)
