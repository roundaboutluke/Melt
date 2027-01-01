// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MeltCore",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "MeltCore", targets: ["MeltCore"]),
    ],
    targets: [
        .target(name: "MeltCore"),
        .testTarget(name: "MeltCoreTests", dependencies: ["MeltCore"]),
    ]
)
