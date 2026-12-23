// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "BattBar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "BattBarCore",
            targets: ["BattBarCore"]
        ),
        .executable(
            name: "battbar-probe",
            targets: ["BattBarProbeCLI"]
        ),
        .executable(
            name: "BattBar",
            targets: ["BattBarApp"]
        )
    ],
    dependencies: [],
    targets: [
        .target(
            name: "BattBarCore",
            dependencies: []
        ),
        .executableTarget(
            name: "BattBarProbeCLI",
            dependencies: ["BattBarCore"]
        ),
        .executableTarget(
            name: "BattBarApp",
            dependencies: ["BattBarCore"]
        ),
        .executableTarget(
            name: "BattBarCoreTests",
            dependencies: ["BattBarCore"],
            path: "Tests/BattBarCoreTests"
        )
    ]
)
