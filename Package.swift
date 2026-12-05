// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "Plaza",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Plaza", targets: ["Plaza"]),
        .library(name: "PlazaCore", targets: ["PlazaCore"]),
        .executable(name: "plaza-spike", targets: ["plaza-spike"]),
    ],
    targets: [
        .target(
            name: "PlazaCore",
            linkerSettings: [
                .linkedFramework("NaturalLanguage"),
                .linkedFramework("Security"),
                .linkedFramework("CryptoKit"),
            ]
        ),
        .executableTarget(
            name: "Plaza",
            dependencies: ["PlazaCore"],
            linkerSettings: [
                .linkedFramework("AVKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .executableTarget(
            name: "plaza-spike",
            dependencies: ["PlazaCore"],
            linkerSettings: [
                .linkedFramework("AVKit"),
                .linkedFramework("AppKit"),
            ]
        ),
        .testTarget(
            name: "PlazaCoreTests",
            dependencies: ["PlazaCore"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
