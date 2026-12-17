// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "GeminiQuota",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "GeminiQuota", targets: ["GeminiQuota"])
    ],
    targets: [
        .executableTarget(
            name: "GeminiQuota",
            path: "Sources/GeminiQuota",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("WebKit"),
                .linkedFramework("IOKit")
            ]
        )
    ]
)
