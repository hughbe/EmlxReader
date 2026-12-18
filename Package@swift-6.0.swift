// swift-tools-version:6.0
// Swift 6 and later build with this manifest, in the Swift 6 language mode. Swift 5.9 and 5.10 use Package.swift, which
// is the same apart from the language mode: keep the two in step.

import PackageDescription

let package = Package(
    name: "EmlxReader",
    products: [
        .library(name: "EmlxReader", targets: ["EmlxReader"]),
    ],
    dependencies: [
        .package(url: "https://github.com/hughbe/MimeReader", from: "1.2.2"),
    ],
    targets: [
        .target(name: "EmlxReader", dependencies: ["MimeReader"]),
        .testTarget(name: "EmlxReaderTests", dependencies: ["EmlxReader", "MimeReader"]),
    ],
    swiftLanguageModes: [.v6]
)
