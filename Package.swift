// swift-tools-version: 6.2
import PackageDescription

let ui: [SwiftSetting] = [.defaultIsolation(MainActor.self)]
// With only the Command Line Tools installed, the testing macros are not found automatically.
let tests: [SwiftSetting] = [.unsafeFlags(["-plugin-path", "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"])]

let package = Package(
    name: "okiba",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "ShelfCore"),
        .executableTarget(name: "Okiba", dependencies: ["ShelfCore"], swiftSettings: ui),
        .testTarget(name: "ShelfCoreTests", dependencies: ["ShelfCore"], swiftSettings: tests),
        .testTarget(name: "OkibaTests", dependencies: ["Okiba", "ShelfCore"], swiftSettings: ui + tests),
    ]
)
