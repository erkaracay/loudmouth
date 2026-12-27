// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Loudmouth",
    platforms: [.macOS("14.4")],
    products: [
        .library(name: "LoudmouthEngine", targets: ["LoudmouthEngine"]),
        .executable(name: "Loudmouth", targets: ["Loudmouth"]),
        .executable(name: "LoudmouthProbe", targets: ["LoudmouthProbe"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1"),
    ],
    targets: [
        .target(
            name: "LoudmouthDSP",
            linkerSettings: [.linkedFramework("CoreAudio")]
        ),
        .target(name: "LoudmouthEngine", dependencies: ["LoudmouthDSP"]),
        .executableTarget(
            name: "Loudmouth",
            dependencies: ["LoudmouthEngine", "LoudmouthDSP", .product(name: "Sparkle", package: "Sparkle")],
            // Where Scripts/build.sh puts Sparkle.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .executableTarget(name: "LoudmouthProbe", dependencies: ["LoudmouthEngine", "LoudmouthDSP"]),
        .testTarget(name: "LoudmouthEngineTests", dependencies: ["LoudmouthEngine", "LoudmouthDSP"]),
        .testTarget(name: "LoudmouthTests", dependencies: ["Loudmouth", "LoudmouthEngine"]),
    ]
)
