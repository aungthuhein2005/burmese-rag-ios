// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BurmeseRAGCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "BurmeseRAGCore", targets: ["BurmeseRAGCore"]),
        .library(name: "LocalLLM", targets: ["LocalLLM"]),
    ],
    targets: [
        // llama.cpp's official prebuilt framework, pinned by checksum.
        .binaryTarget(
            name: "llama",
            url: "https://github.com/ggml-org/llama.cpp/releases/download/b13721/llama-b13721-xcframework.zip",
            checksum: "3028175c92adbabddf5838077d7ae15b2b970dbab0a6e6fc2aead3c74c92a4cf"),
        .target(name: "LocalLLM", dependencies: ["llama"]),
        .testTarget(name: "LocalLLMTests", dependencies: ["LocalLLM", "BurmeseRAGCore"]),
        .target(name: "BurmeseRAGCore", resources: [.copy("Resources/zawgyiUnicodeModel.dat")]),
        .testTarget(name: "BurmeseRAGCoreTests", dependencies: ["BurmeseRAGCore"], resources: [.copy("golden.json")]),
    ]
)
