// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DockPreview",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "DockPreview",
            path: "Sources/DockPreview",
            linkerSettings: [
                // SkyLight provides the window-focus calls used to bring a specific
                // window to the front (also across Spaces).
                .unsafeFlags(["-F/System/Library/PrivateFrameworks", "-framework", "SkyLight"])
            ]
        )
    ]
)
