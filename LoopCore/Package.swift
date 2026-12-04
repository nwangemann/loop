// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LoopCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "LoopCore", targets: ["LoopCore"]),
    ],
    targets: [
        .target(
            name: "LoopCore",
            resources: [.copy("Resources/loopcore.js")]
        ),
        .testTarget(
            name: "LoopCoreTests",
            dependencies: ["LoopCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
