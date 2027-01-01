// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SlimRec",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "SlimRec", targets: ["SlimRec"])
    ],
    targets: [
        .executableTarget(
            name: "SlimRec",
            path: "Sources/SlimRec",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Security"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("AVFAudio"),
                .linkedFramework("AVKit"),
                .linkedFramework("VideoToolbox"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreMediaIO"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("CoreImage"),
                .linkedFramework("Metal"),
                .linkedFramework("IOKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Quartz")
            ]
        ),
        .testTarget(
            name: "SlimRecTests",
            dependencies: ["SlimRec"],
            path: "Tests/SlimRecTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
