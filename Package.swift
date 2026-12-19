// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "HIRFA",
    platforms: [.iOS(.v16)],
    products: [
        .library(name: "HIRFACore", targets: ["HIRFACore"])
    ],
    targets: [
        .target(name: "HIRFACore", path: "Sources/HIRFACore"),
        .testTarget(name: "HIRFACoreTests", dependencies: ["HIRFACore"], path: "Tests/HIRFACoreTests")
    ]
)
