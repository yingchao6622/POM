// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "POMCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "POMCore", targets: ["POMCore"])],
    targets: [
        .target(name: "POMCore", path: ".", exclude: ["Tests", "Views", "Widget", "Components", "README.md", "project.yml", "POM.entitlements"], sources: ["Core", "Models"]),
        .testTarget(name: "POMCoreTests", dependencies: ["POMCore"], path: "Tests")
    ]
)
