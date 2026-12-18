// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "vad",
    platforms: [.macOS("26.0")],
    dependencies: [.package(path: "../../.build/checkouts/WhisperKit")],
    targets: [.executableTarget(name: "vad", dependencies: [.product(name: "WhisperKit", package: "WhisperKit")])],
    swiftLanguageModes: [.v5]
)
