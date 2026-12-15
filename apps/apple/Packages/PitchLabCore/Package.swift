// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PitchLabCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "PitchLabCore", targets: ["PitchLabCore"])],
    targets: [
        .target(name: "PitchLabCore"),
        .testTarget(name: "PitchLabCoreTests", dependencies: ["PitchLabCore"]),
    ]
)
