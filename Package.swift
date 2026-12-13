// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "VideoKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "VideoKit", targets: ["VideoKit"])],
    targets: [
        .target(name: "VideoKit"),
        .testTarget(name: "VideoKitTests", dependencies: ["VideoKit"])
    ]
)
