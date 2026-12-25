// swift-tools-version: 6.0
// ReportMate for Mac: the native SwiftUI fleet dashboard.

import PackageDescription

let package = Package(
    name: "ReportMate",
    platforms: [
        .macOS("27.0")
    ],
    products: [
        .library(name: "ReportMateKit", targets: ["ReportMateKit"]),
        // The dashboard's views, for embedding the dashboard in another SwiftUI app.
        .library(name: "ReportMateUI", targets: ["ReportMateUI"]),
        .executable(name: "ReportMateMac", targets: ["ReportMateMac"]),
    ],
    dependencies: [
        // The generated API types in Sources/ReportMateKit/API/Generated use it.
        .package(url: "https://github.com/apple/swift-openapi-runtime", from: "1.13.4")
    ],
    targets: [
        .target(
            name: "ReportMateKit",
            dependencies: [.product(name: "OpenAPIRuntime", package: "swift-openapi-runtime")],
            path: "Sources/ReportMateKit"
        ),
        .target(
            name: "ReportMateUI",
            dependencies: ["ReportMateKit"],
            path: "Sources/ReportMateUI"
        ),
        .executableTarget(
            name: "ReportMateMac",
            dependencies: ["ReportMateKit", "ReportMateUI"],
            path: "Sources/ReportMateMac",
            exclude: ["Info.plist", "Resources"]
        ),
        .testTarget(
            name: "ReportMateKitTests",
            dependencies: ["ReportMateKit"],
            path: "Tests/ReportMateKitTests"
        ),
    ]
)
