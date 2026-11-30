// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CardDock",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "CardDock", targets: ["CardDockApp"])],
    targets: [
        .target(name: "CardDockCore"),
        .executableTarget(name: "CardDockApp", dependencies: ["CardDockCore"]),
        .testTarget(name: "CardDockCoreTests", dependencies: ["CardDockCore"])
    ]
)
