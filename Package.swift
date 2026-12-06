// swift-tools-version:6.0
// The app's shared rules as a plain Swift package, so they can be built and tested away from Apple platforms
// (Linux, Android). The iPhone app is still built from project.yml; this file changes nothing about it.
import PackageDescription

let package = Package(
    name: "AdventureCore",
    products: [.library(name: "AdventureCore", targets: ["AdventureCore"])],
    dependencies: [
        // Stands in for CryptoKit where Apple's own isn't there.
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0"),
    ],
    targets: [
        .target(
            name: "AdventureCore",
            dependencies: [.product(name: "Crypto", package: "swift-crypto",
                                    condition: .when(platforms: [.linux, .android, .windows]))],
            path: "AdventureVoice/Core",
            swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(
            name: "AdventureCoreTests",
            dependencies: ["AdventureCore"],
            path: "AdventureVoiceTests",
            swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
