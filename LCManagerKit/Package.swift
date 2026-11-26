// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LCManagerKit",
    platforms: [.iOS(.v15), .macOS(.v13)],
    products: [.library(name: "LCManagerKit", targets: ["LCManagerKit"])],
    targets: [
        .target(name: "LCManagerKit"),
        .testTarget(name: "LCManagerKitTests", dependencies: ["LCManagerKit"])
    ]
)
