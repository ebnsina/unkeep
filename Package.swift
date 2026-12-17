// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Unkeep",
  platforms: [.macOS(.v15)],
  targets: [
    .target(name: "UnkeepCore"),
    // Product names differ by more than case: the build folder is case-insensitive.
    .executableTarget(name: "UnkeepApp", dependencies: ["UnkeepCore"], exclude: ["Fonts"]),
    .executableTarget(name: "UnkeepCLI", dependencies: ["UnkeepCore"]),
    .testTarget(name: "UnkeepCoreTests", dependencies: ["UnkeepCore"]),
  ]
)
