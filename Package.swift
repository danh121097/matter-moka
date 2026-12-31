// swift-tools-version: 6.2
import PackageDescription

/// The Rust core, built by `scripts/build-core.sh`.
let core: [LinkerSetting] = [
    .unsafeFlags(["-L\(Context.packageDirectory)/Generated"]),
    // The bridge is statically linked. Keep its internal Rust symbols out of
    // the app's dynamic exports while retaining the normal debug link.
    .linkedLibrary("chat_bridge", .when(configuration: .debug)),
    .unsafeFlags(["-Xlinker", "-hidden-lchat_bridge"], .when(configuration: .release)),
    .linkedFramework("AppKit"),
    .linkedFramework("Security"),
    .linkedFramework("SystemConfiguration")
]

let package = Package(
    name: "MatterMoka",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "MatterMoka", targets: ["MatterMoka"])],
    targets: [
        .executableTarget(
            name: "MatterMoka",
            dependencies: ["ChatCore", "DesignSystem", "SystemAccess", "SignInFeature", "PlacesFeature", "ConversationFeature", "ChatLooks", "FindingFeature", "SettingsFeature"],
            path: "Sources/App",
            exclude: ["Resources"]
        ),
        .target(name: "chat_bridgeFFI", path: "Sources/Core/ChatBridgeFFI"),
        .target(name: "ChatBridge", dependencies: ["chat_bridgeFFI"], path: "Sources/Core/ChatBridge",
                swiftSettings: [.swiftLanguageMode(.v5), .unsafeFlags(["-suppress-warnings"])], linkerSettings: core),
        .target(name: "ChatCore", dependencies: ["ChatBridge"], path: "Sources/Core/ChatCore"),
        .target(name: "DesignSystem", path: "Sources/Core/DesignSystem"),
        .target(name: "SystemAccess", path: "Sources/Core/SystemAccess"),
        .target(name: "SignInFeature", dependencies: ["ChatCore", "DesignSystem"], path: "Sources/Features/SignIn"),
        .target(name: "ChatLooks", dependencies: ["ChatCore", "DesignSystem"], path: "Sources/Core/ChatLooks"),
        .target(name: "FindingFeature", dependencies: ["ChatCore", "ChatLooks", "DesignSystem"], path: "Sources/Features/Finding"),
        .target(name: "SettingsFeature", dependencies: ["ChatCore", "ChatLooks", "DesignSystem", "SystemAccess"], path: "Sources/Features/Settings"),
        .target(name: "PlacesFeature", dependencies: ["ChatCore", "ChatLooks", "DesignSystem"], path: "Sources/Features/Places"),
        .target(name: "ConversationFeature", dependencies: ["ChatCore", "ChatLooks", "DesignSystem"], path: "Sources/Features/Conversation"),
        .testTarget(name: "ChatCoreTests", dependencies: ["ChatCore"]),
        .testTarget(name: "DesignSystemTests", dependencies: ["DesignSystem"]),
        .testTarget(name: "ConversationTests", dependencies: ["ConversationFeature", "ChatCore", "ChatLooks", "DesignSystem"]),
        .testTarget(name: "AppTests", dependencies: ["MatterMoka", "ChatCore", "ChatLooks", "ConversationFeature", "DesignSystem", "FindingFeature", "PlacesFeature", "SettingsFeature", "SignInFeature"]),
        .testTarget(name: "SystemAccessTests", dependencies: ["SystemAccess"])
    ]
)
