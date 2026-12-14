// swift-tools-version: 5.9
// Flutter looks for the manifest at macos/<plugin_name>/Package.swift.

import PackageDescription

let package = Package(
    name: "flutter_sharing_intent",
    platforms: [
        // FlutterFramework (below) requires macOS 10.15, Flutter's own minimum.
        .macOS("10.15"),
    ],
    products: [
        .library(name: "flutter-sharing-intent", targets: ["flutter_sharing_intent"]),
    ],
    dependencies: [
        // Resolved by Flutter's tooling (Flutter 3.41+): it points at the Flutter engine.
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
    ],
    targets: [
        .target(
            name: "flutter_sharing_intent",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
            ]
        ),
    ]
)
