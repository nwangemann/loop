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
        // Writes the play mode's sounds as WAV files (scripts/audition.sh). The app does not
        // use it.
        .executableTarget(
            name: "Audition",
            dependencies: ["LoopCore"]
        ),
        .testTarget(
            name: "LoopCoreTests",
            dependencies: ["LoopCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
