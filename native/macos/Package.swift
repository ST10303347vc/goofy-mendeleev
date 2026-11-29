// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GoofyNativeMac",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "GoofyNativeMac", targets: ["GoofyNativeMac"])],
    targets: [
        .executableTarget(name: "GoofyNativeMac"),
        .testTarget(name: "GoofyNativeMacTests", dependencies: ["GoofyNativeMac"])
    ]
)
