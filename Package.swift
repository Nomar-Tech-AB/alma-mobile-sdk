// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AlmaSDK",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "AlmaSDK", targets: ["AlmaSDK"])
    ],
    targets: [
        .target(name: "AlmaSDK"),
        .testTarget(name: "AlmaSDKTests", dependencies: ["AlmaSDK"])
    ]
)
