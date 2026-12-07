// swift-tools-version:6.0
// The app's shared rules as a plain Swift package, so they can be built and tested away from Apple platforms
// (Linux, Android). The iPhone app is still built from project.yml; this file changes nothing about it.
import PackageDescription

let package = Package(
    name: "AdventureCore",
    products: [
        .library(name: "AdventureCore", targets: ["AdventureCore"]),
        // spike/android-bridge: the library an Android test app loads.
        .library(name: "AdventureBridge", type: .dynamic, targets: ["AdventureBridge"]),
    ],
    dependencies: [
        // Stands in for CryptoKit where Apple's own isn't there.
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0"),
    ],
    targets: [
        .target(
            name: "AdventureCore",
            dependencies: [.product(name: "Crypto", package: "swift-crypto",
                                    condition: .when(platforms: [.linux, .android, .windows]))],
            path: "AdventureVoice",
            // Core: the pure rules. Engine: stores and services that need nothing from Apple either.
            sources: ["Core", "Engine"],
            swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(
            name: "AdventureCoreTests",
            dependencies: ["AdventureCore"],
            path: "AdventureVoiceTests",
            swiftSettings: [.swiftLanguageMode(.v5)]),
        .target(name: "CJNI", path: "spike/android-bridge/swift/CJNI"),
        .target(
            name: "AdventureBridge",
            dependencies: ["AdventureCore", "CJNI"],
            path: "spike/android-bridge/swift/AdventureBridge",
            swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(
            name: "AdventureBridgeTests",
            dependencies: ["AdventureBridge"],
            path: "spike/android-bridge/swift/Tests",
            swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
