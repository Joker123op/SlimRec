// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PrismRec",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "PrismRec", targets: ["PrismRec"])
    ],
    targets: [
        .executableTarget(
            name: "PrismRec",
            path: "Sources/PrismRec",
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
            name: "PrismRecTests",
            dependencies: ["PrismRec"],
            path: "Tests/PrismRecTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
