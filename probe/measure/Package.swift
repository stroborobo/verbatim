// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "measure",
    platforms: [.macOS("26.0")],
    dependencies: [.package(path: "../..")],
    targets: [.executableTarget(name: "measure", dependencies: [
        .product(name: "Verbatim", package: "Verbatim"), .product(name: "VerbatimParakeet", package: "Verbatim"),
        .product(name: "VerbatimApple", package: "Verbatim")])],
    swiftLanguageModes: [.v5]
)
