// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AppleMusicChorus",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "ChorusCore", targets: ["ChorusCore"]),
        .executable(name: "AppleMusicChorus", targets: ["AppleMusicChorus"])
    ],
    targets: [
        .target(
            name: "ChorusCore",
            path: "Sources/ChorusCore",
            resources: [
                .copy("Resources/hot_chorus_seed.json")
            ]
        ),
        .executableTarget(
            name: "AppleMusicChorus",
            dependencies: ["ChorusCore"],
            path: "Sources/AppleMusicChorus",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "ChorusCoreTests",
            dependencies: ["ChorusCore"],
            path: "Tests/ChorusCoreTests"
        )
    ]
)
