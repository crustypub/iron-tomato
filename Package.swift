// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "IronTomato",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "IronTomatoCore", targets: ["IronTomatoCore"]),
        .executable(name: "IronTomato", targets: ["IronTomato"]),
        .executable(name: "irontomato-helper", targets: ["IronTomatoHelper"]),
        .executable(name: "irontomato-ctl", targets: ["IronTomatoCTL"]),
    ],
    targets: [
        .target(name: "IronTomatoCore"),
        .executableTarget(name: "IronTomato", dependencies: ["IronTomatoCore"]),
        .executableTarget(name: "IronTomatoHelper", dependencies: ["IronTomatoCore"]),
        .executableTarget(name: "IronTomatoCTL", dependencies: ["IronTomatoCore"]),
        .testTarget(name: "IronTomatoCoreTests", dependencies: ["IronTomatoCore"]),
    ],
    swiftLanguageVersions: [.v5]
)
