// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PaperPulse",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "PaperPulse", targets: ["PaperPulse"]),
        .executable(name: "PaperPulseTestRunner", targets: ["PaperPulseTestRunner"]),
        .library(name: "PaperPulseCore", targets: ["PaperPulseCore"])
    ],
    targets: [
        .target(
            name: "PaperPulseCore",
            resources: [
                .process("Resources")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "PaperPulse",
            dependencies: ["PaperPulseCore"],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "PaperPulseTestRunner",
            dependencies: ["PaperPulseCore"],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
