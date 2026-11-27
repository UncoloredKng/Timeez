// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TimeezKit",
    defaultLocalization: "fr",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
        .watchOS(.v10)
    ],
    products: [
        .library(name: "TimeezKit", targets: ["TimeezKit"])
    ],
    targets: [
        .target(name: "TimeezKit"),
        .testTarget(name: "TimeezKitTests", dependencies: ["TimeezKit"])
    ]
)
