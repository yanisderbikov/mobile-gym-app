// swift-tools-version:5.9
// Lets the app's core logic (GYM/Core, Foundation-only) be unit-tested on the Mac with `swift test`,
// without a simulator. The iOS app itself is built from GYM.xcodeproj and compiles the same files.
import PackageDescription

let package = Package(
    name: "GymCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "GymCore", targets: ["GymCore"]),
    ],
    targets: [
        .target(name: "GymCore", path: "GYM/Core"),
        .testTarget(name: "GymCoreTests", dependencies: ["GymCore"], path: "Tests/GymCoreTests"),
    ]
)
