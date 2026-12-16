// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AndroidMirror",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "AndroidMirror", targets: ["AndroidMirror"])
    ],
    targets: [
        .executableTarget(name: "AndroidMirror")
    ]
)
