// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FCPXLocalizer",
    platforms: [.macOS(.v12)],
    products: [
        .executable(name: "FCPXLocalizer", targets: ["FCPXLocalizer"])
    ],
    targets: [
        .executableTarget(
            name: "FCPXLocalizer",
            path: "Sources/FCPXLocalizer",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Security"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(
            name: "FCPXLocalizerTests",
            dependencies: ["FCPXLocalizer"],
            path: "Tests/FCPXLocalizerTests"
        )
    ]
)
