// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "assets",
    platforms: [.macOS("26.0")],
    dependencies: [.package(path: "../..")],
    targets: [.executableTarget(name: "assets", dependencies: [
        .product(name: "Verbatim", package: "Verbatim"), .product(name: "VerbatimApple", package: "Verbatim")])],
    swiftLanguageModes: [.v5]
)
