// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BurmeseRAGCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "BurmeseRAGCore", targets: ["BurmeseRAGCore"])],
    targets: [
        .target(name: "BurmeseRAGCore", resources: [.copy("Resources/zawgyiUnicodeModel.dat")]),
        .testTarget(name: "BurmeseRAGCoreTests", dependencies: ["BurmeseRAGCore"], resources: [.copy("golden.json")]),
    ]
)
