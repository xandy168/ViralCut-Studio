// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ViralCutStudioModules",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "ViralCutCore", targets: ["ViralCutCore"]),
        .library(name: "ViralCutYouTube", targets: ["ViralCutYouTube"]),
        .library(name: "ViralCutAIClip", targets: ["ViralCutAIClip"]),
        .library(name: "ViralCutVideoGen", targets: ["ViralCutVideoGen"]),
        .library(name: "ViralCutEditsBridge", targets: ["ViralCutEditsBridge"]),
        .library(name: "ViralCutInsta360", targets: ["ViralCutInsta360"]),
        .library(name: "ViralCutPublishing", targets: ["ViralCutPublishing"])
    ],
    targets: [
        .target(name: "ViralCutCore", path: "Modules/Core"),
        .target(name: "ViralCutYouTube", dependencies: ["ViralCutCore"], path: "Modules/YouTube"),
        .target(name: "ViralCutAIClip", dependencies: ["ViralCutCore"], path: "Modules/AIClip"),
        .target(name: "ViralCutVideoGen", dependencies: ["ViralCutCore"], path: "Modules/VideoGen"),
        .target(name: "ViralCutEditsBridge", dependencies: ["ViralCutCore"], path: "Modules/EditsBridge"),
        .target(name: "ViralCutInsta360", dependencies: ["ViralCutCore"], path: "Modules/Insta360"),
        .target(
            name: "ViralCutPublishing",
            dependencies: ["ViralCutCore", "ViralCutYouTube", "ViralCutInsta360"],
            path: "Modules/Publishing"
        ),
        .testTarget(
            name: "ViralCutCoreTests",
            dependencies: ["ViralCutCore"],
            path: "Tests/CoreTests"
        ),
        .testTarget(
            name: "ViralCutInsta360Tests",
            dependencies: ["ViralCutInsta360"],
            path: "Tests/Insta360Tests"
        ),
        .testTarget(
            name: "ViralCutAIClipTests",
            dependencies: ["ViralCutAIClip"],
            path: "Tests/AIClipTests"
        ),
        .testTarget(
            name: "ViralCutModuleIntegrationTests",
            dependencies: ["ViralCutVideoGen", "ViralCutEditsBridge", "ViralCutYouTube", "ViralCutCore"],
            path: "Tests/ModuleIntegrationTests"
        )
    ]
)
