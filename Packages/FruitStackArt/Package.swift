// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "FruitStackArt",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "FruitStackArt", targets: ["FruitStackArt"]),
        .executable(name: "art-export", targets: ["ArtExport"]),
    ],
    targets: [
        .target(name: "FruitStackArt"),
        .executableTarget(name: "ArtExport", dependencies: ["FruitStackArt"]),
    ]
)
