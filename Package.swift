// swift-tools-version: 6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "MacCleaner",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .target(
            name: "MacCleanerCore",
            resources: [.process("Resources")]
        ),
        .executableTarget(
            name: "MacCleaner",
            dependencies: ["MacCleanerCore"]
        ),
        .testTarget(
            name: "MacCleanerTests",
            dependencies: ["MacCleanerCore"]
        )
    ]
)
