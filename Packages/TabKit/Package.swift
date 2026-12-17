// swift-tools-version: 6.4
import PackageDescription

let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "TabKit",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "TabKit", targets: ["TabKit"]),
        .library(name: "TabRender", targets: ["TabRender"]),
        .executable(name: "tabtool", targets: ["tabtool"]),
    ],
    targets: [
        .target(name: "TabKit", swiftSettings: strict),
        // Layout and drawing: Core Graphics and Core Text only, no AppKit.
        .target(name: "TabRender", dependencies: ["TabKit"], swiftSettings: strict),
        .executableTarget(
            name: "tabtool", dependencies: ["TabKit", "TabRender"], swiftSettings: strict),
        .testTarget(
            name: "TabKitTests", dependencies: ["TabKit", "TabRender"], swiftSettings: strict),
    ]
)
