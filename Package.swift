// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ClickKeys",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "ClickKeys", targets: ["ClickKeys"])],
    targets: [
        .target(name: "KeyCore"),
        .executableTarget(name: "ClickKeys", dependencies: ["KeyCore"]),
        .testTarget(name: "KeyCoreTests", dependencies: ["KeyCore"])
    ]
)
