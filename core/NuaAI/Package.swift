// swift-tools-version: 6.0
// The AI core for Swift. Run ../scripts/build-apple.sh first: it makes the framework and the Swift file.

import PackageDescription

let package = Package(
    name: "NuaAI",
    platforms: [.macOS(.v14)],
    products: [.library(name: "NuaAI", targets: ["NuaAI"])],
    targets: [
        .binaryTarget(name: "NuaAIFFI", path: "NuaAIFFI.xcframework"),
        .target(
            name: "NuaAI",
            dependencies: ["NuaAIFFI"],
            linkerSettings: [
                .linkedFramework("Security"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("SystemConfiguration"),
            ]
        ),
    ]
)
