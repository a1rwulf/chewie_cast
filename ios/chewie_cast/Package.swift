// swift-tools-version: 5.9
//
// Swift Package Manager support. The plugin keeps the podspec alongside this so
// both toolchains work; Flutter projects that have moved off CocoaPods — which
// is increasingly the default — need this file to resolve the plugin at all.

import PackageDescription

let package = Package(
    name: "chewie_cast",
    platforms: [
        .iOS("15.0")
    ],
    products: [
        .library(
            name: "chewie-cast",
            targets: ["chewie_cast"]
        )
    ],
    // Supplied by the Flutter tool next to the plugin; without it Flutter warns
    // that the plugin cannot see the Flutter framework under Swift Package Manager.
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "chewie_cast",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ]
        )
    ]
)
