// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CCFGlass",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "CCFGlass", targets: ["CCFGlass"]),
        .executable(name: "CCFGlassTestRunner", targets: ["CCFGlassTestRunner"]),
        .library(name: "CCFGlassCore", targets: ["CCFGlassCore"])
    ],
    targets: [
        .target(
            name: "CCFGlassCore",
            resources: [
                .process("Resources")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "CCFGlass",
            dependencies: ["CCFGlassCore"],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "CCFGlassTestRunner",
            dependencies: ["CCFGlassCore"],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
