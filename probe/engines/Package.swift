// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "probe",
    platforms: [.macOS("26.0")],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.3"),
        .package(url: "https://github.com/argmaxinc/WhisperKit.git", exact: "1.1.1"),
    ],
    targets: [.executableTarget(name: "probe", dependencies: [
        .product(name: "FluidAudio", package: "FluidAudio"),
        .product(name: "WhisperKit", package: "WhisperKit")])],
    swiftLanguageModes: [.v5]
)
