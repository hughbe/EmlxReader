// swift-tools-version:5.9
// Swift 5.9 and 5.10 build with this manifest. Swift 6 and later use Package@swift-6.0.swift, which is the same but
// builds in the Swift 6 language mode: keep the two in step.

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
    ]
)
