// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "HirfaCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "HirfaCore", targets: ["HirfaCore"])],
    targets: [
        .target(name: "HirfaCore"),
        .testTarget(name: "HirfaCoreTests", dependencies: ["HirfaCore"])
    ]
)
