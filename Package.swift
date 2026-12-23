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
        // Shared with the owner's other apps. A copy, because CI can't fetch the private package:
        // see tools/sync-adoniskit.sh. Never edit it here.
        .target(name: "AdonisKit", path: "Vendor/AdonisKit", exclude: ["SOURCE.txt"]),
        .target(
            name: "PlazaCore",
            dependencies: ["AdonisKit"],
            linkerSettings: [
                .linkedFramework("NaturalLanguage"),
                .linkedFramework("Security"),
                .linkedFramework("CryptoKit"),
            ]
        ),
        .executableTarget(
            name: "Plaza",
            dependencies: ["AdonisKit", "PlazaCore"],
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
            dependencies: ["AdonisKit", "PlazaCore"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
