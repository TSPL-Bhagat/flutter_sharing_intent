// swift-tools-version: 5.9
// Flutter looks for the manifest at ios/<plugin_name>/Package.swift.

import PackageDescription

let package = Package(
    name: "flutter_sharing_intent",
    platforms: [
        // FlutterFramework (below) requires iOS 13.0, Flutter's own minimum.
        .iOS("13.0"),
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
            ],
            // Tools version 5.9 builds in Swift 5 language mode, so no Swift 6 strict concurrency.
            resources: [
                .process("PrivacyInfo.xcprivacy"),
            ]
        ),
    ]
)
