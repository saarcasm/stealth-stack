// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StealthWidgetCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "StealthWidgetCore",
            targets: ["StealthWidgetCore"]
        )
    ],
    targets: [
        .target(
            name: "StealthWidgetCore"
        ),
        .testTarget(
            name: "StealthWidgetCoreTests",
            dependencies: ["StealthWidgetCore"]
        )
    ]
)
