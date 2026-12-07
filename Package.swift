// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AkikomaruCore",
    platforms: [.iOS(.v16)],
    products: [.library(name: "AkikomaruCore", targets: ["AkikomaruCore"])],
    targets: [
        .target(name: "AkikomaruCore", path: "Akikomaru/Core"),
        .testTarget(name: "AkikomaruCoreTests", dependencies: ["AkikomaruCore"])
    ]
)
