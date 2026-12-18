// swift-tools-version: 6.0
import PackageDescription

// The libraries are checked for data races as in Swift 6 mode (the language mode stays 5: FluidAudio and
// WhisperKit are not Sendable-clean). The command line's `unsafeFlags` only affects the executable target, so
// the library products work as dependencies (probe/consumer).
let strict: [SwiftSetting] = [.enableExperimentalFeature("StrictConcurrency")]

let package = Package(
    name: "Verbatim",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "Verbatim", targets: ["Verbatim"]),
        .library(name: "VerbatimParakeet", targets: ["VerbatimParakeet"]),
        .library(name: "VerbatimWhisper", targets: ["VerbatimWhisper"]),
        .library(name: "VerbatimApple", targets: ["VerbatimApple"]),
        .executable(name: "VerbatimCLI", targets: ["VerbatimCLI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.3"),
        .package(url: "https://github.com/argmaxinc/WhisperKit.git", exact: "1.1.1"),
    ],
    targets: [
        .target(name: "Verbatim", swiftSettings: strict),
        .target(name: "VerbatimParakeet", dependencies: [
            "Verbatim", .product(name: "FluidAudio", package: "FluidAudio"),
        ], swiftSettings: strict),
        .target(name: "VerbatimWhisper", dependencies: [
            "Verbatim", .product(name: "WhisperKit", package: "WhisperKit"),
        ], swiftSettings: strict),
        .target(name: "VerbatimApple", dependencies: ["Verbatim"], swiftSettings: strict),
        .executableTarget(
            name: "VerbatimCLI",
            dependencies: ["Verbatim", "VerbatimParakeet", "VerbatimWhisper", "VerbatimApple"],
            exclude: ["Info.plist"],
            linkerSettings: [
                // A command line tool has no bundle: the embedded Info.plist carries
                // the usage text macOS asks for before speech recognition.
                .unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist",
                              "-Xlinker", "Sources/VerbatimCLI/Info.plist"]),
            ]
        ),
        .testTarget(name: "VerbatimTests", dependencies: [
            "Verbatim", "VerbatimParakeet", "VerbatimWhisper", "VerbatimApple", "VerbatimCLI",
        ]),
    ],
    swiftLanguageModes: [.v5]
)
