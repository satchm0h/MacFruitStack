// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "FruitStackCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "FruitStackCore", targets: ["FruitStackCore"]),
    ],
    targets: [
        .target(name: "FruitStackCore"),
        .testTarget(name: "FruitStackCoreTests", dependencies: ["FruitStackCore"]),
    ]
)
