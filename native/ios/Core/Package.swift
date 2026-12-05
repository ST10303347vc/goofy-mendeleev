// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "GoofyCore", platforms: [.iOS(.v16), .macOS(.v13)], products: [.library(name: "GoofyCore", targets: ["GoofyCore"])], targets: [.target(name: "GoofyCore"), .testTarget(name: "GoofyCoreTests", dependencies: ["GoofyCore"])])
