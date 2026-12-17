// swift-tools-version: 6.4
import PackageDescription

let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "TabKit",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "TabKit", targets: ["TabKit"]),
        .executable(name: "tabtool", targets: ["tabtool"]),
    ],
    targets: [
        .target(name: "TabKit", swiftSettings: strict),
        .executableTarget(name: "tabtool", dependencies: ["TabKit"], swiftSettings: strict),
        .testTarget(name: "TabKitTests", dependencies: ["TabKit"], swiftSettings: strict),
    ]
)
