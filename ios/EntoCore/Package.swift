// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "EntoCore",
    platforms: [.iOS(.v17), .macOS(.v14), .macCatalyst(.v17)],
    products: [.library(name: "EntoCore", targets: ["EntoCore"])],
    targets: [
        .target(name: "EntoCore"),
        .testTarget(name: "EntoCoreTests", dependencies: ["EntoCore"]),
    ]
)
