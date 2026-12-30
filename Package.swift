// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Fovea",
    platforms: [.macOS("12.0")],
    targets: [
        .target(name: "CCore", cSettings: [.unsafeFlags(["-O3"])]),
        .executableTarget(
            name: "Fovea",
            dependencies: ["CCore"],
            swiftSettings: [.unsafeFlags(["-Ounchecked", "-wmo"], .when(configuration: .release))],
            linkerSettings: [
                .linkedFramework("AppKit"), .linkedFramework("Metal"), .linkedFramework("QuartzCore"),
                .linkedFramework("GameController"), .linkedFramework("IOKit"),
                .linkedFramework("AVFoundation"), .linkedFramework("CoreAudio"),
                // Drop libraries nothing uses. Some of them do not exist on older macOS versions.
                .unsafeFlags(["-Xlinker", "-dead_strip_dylibs", "-Xlinker", "-dead_strip"]),
            ]),
    ]
)
