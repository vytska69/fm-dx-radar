// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DXCore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "DXCore", targets: ["DXCore"])],
    targets: [
        .target(name: "DXCore"),
        .testTarget(name: "DXCoreTests", dependencies: ["DXCore"]),
    ]
)
