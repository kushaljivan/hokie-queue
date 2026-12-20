// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HokieQueueCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "HokieQueueCore", targets: ["HokieQueueCore"])],
    targets: [
        .target(name: "HokieQueueCore"),
        .testTarget(name: "HokieQueueCoreTests", dependencies: ["HokieQueueCore"]),
    ]
)
