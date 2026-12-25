// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Loudmouth",
    platforms: [.macOS("14.4")],
    products: [
        .library(name: "LoudmouthEngine", targets: ["LoudmouthEngine"]),
        .executable(name: "LoudmouthProbe", targets: ["LoudmouthProbe"]),
    ],
    targets: [
        .target(
            name: "LoudmouthDSP",
            linkerSettings: [.linkedFramework("CoreAudio")]
        ),
        .target(name: "LoudmouthEngine", dependencies: ["LoudmouthDSP"]),
        .executableTarget(name: "LoudmouthProbe", dependencies: ["LoudmouthEngine", "LoudmouthDSP"]),
        .testTarget(name: "LoudmouthEngineTests", dependencies: ["LoudmouthEngine", "LoudmouthDSP"]),
    ]
)
