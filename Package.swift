// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TypeLogger",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(
            name: "TypeLogger",
            targets: ["TypeLogger"]
        ),
    ],
    targets: [
        .executableTarget(
            name: "TypeLogger",
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "TypeLoggerTests",
            dependencies: ["TypeLogger"]
        ),
    ]
)
