// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "IPADesk",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "IPADeskCore", targets: ["IPADeskCore"]),
        .executable(name: "IPADesk", targets: ["IPADeskApp"])
    ],
    targets: [
        .target(name: "IPADeskCore"),
        .executableTarget(name: "IPADeskApp", dependencies: ["IPADeskCore"]),
        .testTarget(name: "IPADeskCoreTests", dependencies: ["IPADeskCore"])
    ]
)
