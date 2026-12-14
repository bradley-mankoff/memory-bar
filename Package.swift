// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MemoryBar",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "MemoryBar", targets: ["MemoryBar"]),
        .executable(name: "memory-bar-snapshot", targets: ["memory-bar-snapshot"]),
        .library(name: "MemoryCore", targets: ["MemoryCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/bradley-mankoff/bar-kit", from: "0.1.0"),
    ],
    targets: [
        .target(
            name: "MemoryCore",
            dependencies: [.product(name: "BarSnapshot", package: "bar-kit")],
            path: "Sources/MemoryCore"
        ),
        .executableTarget(
            name: "MemoryBar",
            dependencies: ["MemoryCore", .product(name: "BarSnapshot", package: "bar-kit"), .product(name: "BarKitUI", package: "bar-kit")],
            path: "Sources/MemoryBar"
        ),
        .executableTarget(
            name: "memory-bar-snapshot",
            dependencies: ["MemoryCore", .product(name: "BarSnapshot", package: "bar-kit")],
            path: "Sources/MemoryBarSnapshot"
        ),
        .testTarget(
            name: "MemoryCoreTests",
            dependencies: ["MemoryCore", .product(name: "BarSnapshot", package: "bar-kit"), .product(name: "BarKitUI", package: "bar-kit")],
            path: "Tests/MemoryCoreTests"
        ),
        .testTarget(name: "InstallTests", dependencies: [], path: "Tests/InstallTests"),
    ]
)
