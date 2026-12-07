// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ObserveModeGate",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "ObserveModeGate", targets: ["ObserveModeGate"])
    ],
    targets: [
        .target(name: "ObserveModeGate"),
        .testTarget(name: "ObserveModeGateTests", dependencies: ["ObserveModeGate"])
    ]
)
