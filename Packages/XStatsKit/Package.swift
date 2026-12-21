// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "XStatsKit",
  defaultLocalization: "zh-Hans",
  platforms: [.macOS(.v14)],
  products: [
    .library(name: "CaptureCore", targets: ["CaptureCore"]),
    .library(name: "CaptureUI", targets: ["CaptureUI"]),
    .library(name: "Localization", targets: ["Localization"]),
    .library(name: "DockIcons", targets: ["DockIcons"]),
    .library(name: "FinderDocuments", targets: ["FinderDocuments"]),
    .library(name: "AIUsage", targets: ["AIUsage"]),
    .library(name: "SMC", targets: ["SMC"]),
    .library(name: "Metrics", targets: ["Metrics"]),
    .library(name: "HelperShared", targets: ["HelperShared"]),
    .library(name: "Cleaner", targets: ["Cleaner"]),
    .library(name: "Updates", targets: ["Updates"]),
    .library(name: "CLIKit", targets: ["CLIKit"]),
    .library(name: "AppControl", targets: ["AppControl"]),
    .library(name: "WidgetData", targets: ["WidgetData"]),
    .library(name: "XStatsUI", targets: ["XStatsUI"]),
    .library(name: "AudioControl", targets: ["AudioControl"]),
    .library(name: "NetworkObservation", targets: ["NetworkObservation"]),
  ],
  dependencies: [
    .package(url: "https://github.com/6tail/tyme4swift.git", exact: "1.5.1"),
    .package(url: "https://github.com/sparkle-project/Sparkle.git", exact: "2.11.0"),
    .package(
      url: "https://github.com/SDWebImage/libwebp-Xcode.git",
      revision: "2b5256c29ff4e20f2a0d5ee863b62b1a22144434"),
  ],
  targets: [
    .target(name: "CaptureCore", dependencies: ["Localization"]),
    .target(
      name: "CaptureUI",
      dependencies: [
        "CaptureCore", "Localization", "DockIcons", "Updates",
        .product(name: "Sparkle", package: "Sparkle"),
      ]),
    .testTarget(name: "CaptureCoreTests", dependencies: ["CaptureCore"]),
    .testTarget(name: "CaptureUITests", dependencies: ["CaptureUI"]),
    .target(name: "Localization", resources: [.process("Resources")]),
    .target(name: "DockIcons", dependencies: ["Localization"], exclude: ["Resources"]),
    .testTarget(name: "DockIconsTests", dependencies: ["DockIcons"]),
    .target(
      name: "FinderDocuments", dependencies: ["Localization"], resources: [.copy("Templates")]),
    .testTarget(name: "FinderDocumentsTests", dependencies: ["FinderDocuments", "Localization"]),
    .target(name: "MagpieHTTP", linkerSettings: [.linkedLibrary("curl")]),
    .target(name: "AIUsage", dependencies: ["MagpieHTTP"]),
    .target(name: "SMC", dependencies: ["Localization"]),
    .target(
      name: "Metrics", dependencies: ["SMC", "Localization"],
      linkerSettings: [.linkedLibrary("IOReport")]),
    .target(name: "HelperShared", dependencies: ["Localization"]),
    .target(name: "Cleaner", dependencies: ["Localization"]),
    .target(
      name: "Updates",
      dependencies: [
        "Localization", "NetworkObservation", .product(name: "Sparkle", package: "Sparkle"),
      ]),
    .target(name: "WidgetData"),
    .target(name: "AppControl", dependencies: ["Localization", "WidgetData"]),
    .target(name: "CLIKit", dependencies: ["AppControl", "Localization"]),
    .testTarget(name: "AppControlTests", dependencies: ["AppControl", "WidgetData", "CLIKit"]),
    .target(
      name: "AudioDSP", publicHeadersPath: "include",
      linkerSettings: [.linkedFramework("CoreAudio")]),
    .target(name: "AudioControl", dependencies: ["AudioDSP"]),
    .target(name: "NetworkObservation", dependencies: ["Localization"]),
    .target(
      name: "XStatsUI",
      dependencies: [
        "CaptureUI", "CaptureCore", "NetworkObservation", "AudioControl", "AIUsage", "Localization",
        "Metrics", "SMC", "HelperShared", "Cleaner", "Updates", "WidgetData", "AppControl",
        "FinderDocuments", "DockIcons",
        .product(name: "Tyme4Swift", package: "tyme4swift"),
        .product(name: "Sparkle", package: "Sparkle"),
        .product(name: "libwebp", package: "libwebp-Xcode"),
      ],
      resources: [
        .copy("Resources/Flags"), .copy("Resources/Logos"), .copy("Resources/Legal"),
        .copy("Resources/NetworkGeography"), .copy("Resources/ReleaseHighlights.json"),
        .copy("Resources/RestCompanion"), .process("Resources/RestBackgrounds"),
        .copy("Resources/CalendarArtwork"),
      ]),
    .testTarget(name: "MetricsTests", dependencies: ["Metrics", "SMC"]),
    .testTarget(name: "CleanerTests", dependencies: ["Cleaner"]),
    .testTarget(name: "HelperSharedTests", dependencies: ["HelperShared"]),
    .testTarget(name: "UpdatesTests", dependencies: ["Updates"]),
    .testTarget(
      name: "XStatsUITests",
      dependencies: ["XStatsUI", "Metrics", "Localization", "Updates", "DockIcons"]),
    .testTarget(name: "LocalizationTests", dependencies: ["Localization"]),
    .testTarget(name: "AIUsageTests", dependencies: ["AIUsage"]),
    .testTarget(name: "WidgetDataTests", dependencies: ["WidgetData"]),
    .testTarget(name: "AudioControlTests", dependencies: ["AudioControl", "AudioDSP"]),
    .testTarget(name: "NetworkObservationTests", dependencies: ["NetworkObservation"]),
  ],
  swiftLanguageModes: [.v6]
)
