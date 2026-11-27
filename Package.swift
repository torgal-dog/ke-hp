// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "KEHP",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "KEHPCore", targets: ["KEHPCore"]),
        .executable(name: "KEHP", targets: ["KEHPApp"])
    ],
    targets: [
        .target(
            name: "KEHPCore",
            path: "Sources/KEHPCore"
        ),
        .executableTarget(
            name: "KEHPApp",
            dependencies: ["KEHPCore"],
            path: "Sources/KEHPApp"
        ),
        .testTarget(
            name: "KEHPCoreTests",
            dependencies: ["KEHPCore"],
            path: "Tests/KEHPCoreTests"
        )
    ]
)
