// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Tono",
    defaultLocalization: "en",
    platforms: [.macOS("14.2")],
    targets: [
        .executableTarget(
            name: "Tono",
            path: "Sources/Equalizer",
            swiftSettings: [.unsafeFlags(["-Ounchecked"])]
        )
    ]
)
