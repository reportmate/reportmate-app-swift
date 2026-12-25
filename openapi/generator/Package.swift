// swift-tools-version: 6.0
// Pins the generator that writes Sources/ReportMateKit/API/Generated. It is kept
// out of the app's own package so that building the app does not build it.
// Run it with scripts/generate-api-types.sh.

import PackageDescription

let package = Package(
    name: "APIGenerator",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/apple/swift-openapi-generator", exact: "1.14.4")
    ],
    targets: [.target(name: "Pin")]
)
