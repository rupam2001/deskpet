// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Deskpet",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Deskpet",
            path: "Sources/Deskpet",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Speech"),
            ]
        )
    ]
)
