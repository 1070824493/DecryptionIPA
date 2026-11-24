// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "IPADesk",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "IPADeskCore", targets: ["IPADeskCore"]),
        .executable(name: "IPADesk", targets: ["IPADeskApp"]),
        .executable(name: "IPADeskEnrollmentHelper", targets: ["IPADeskEnrollmentHelper"])
    ],
    targets: [
        .target(name: "IPADeskCore"),
        .executableTarget(name: "IPADeskApp", dependencies: ["IPADeskCore"]),
        .executableTarget(name: "IPADeskEnrollmentHelper"),
        .testTarget(name: "IPADeskCoreTests", dependencies: ["IPADeskCore"])
    ]
)
