// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "NetDashCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "NetDashCore", targets: ["NetDashCore"]),
        .library(name: "NetDashUI", targets: ["NetDashUI"]),
    ],
    targets: [
        .target(name: "NetDashCore"),
        .target(name: "NetDashUI", dependencies: ["NetDashCore"]),
        .testTarget(name: "NetDashCoreTests", dependencies: ["NetDashCore"]),
    ]
)
