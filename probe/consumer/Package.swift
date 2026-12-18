// swift-tools-version: 6.0
// A package that depends on Verbatim's libraries only (library products, by path), as an app would.
import PackageDescription
let package = Package(
    name: "consumer", platforms: [.macOS("26.0")],
    dependencies: [.package(path: "../..")],
    targets: [.executableTarget(name: "consumer", dependencies: [
        .product(name: "Verbatim", package: "Verbatim"), .product(name: "VerbatimParakeet", package: "Verbatim")])],
    swiftLanguageModes: [.v5])
