// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "VideoKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "VideoKit", targets: ["VideoKit"])],
    targets: [
        .target(name: "VideoKit", resources: [.process("Resources")]),
        .testTarget(name: "VideoKitTests", dependencies: ["VideoKit"])
    ]
)
