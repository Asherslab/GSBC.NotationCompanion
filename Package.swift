// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "GSBC.NotationCompanion",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "NotationModel", targets: ["NotationModel"]),
        .library(name: "NotationRender", targets: ["NotationRender"]),
        .library(name: "ProPresenterKit", targets: ["ProPresenterKit"]),
        .library(name: "NotationOutput", targets: ["NotationOutput"]),
        .executable(name: "NotationCompanion", targets: ["NotationCompanion"]),
        .executable(name: "notation-tool", targets: ["notation-tool"]),
    ],
    dependencies: [
        // Pinned by revision (= tag version-6.4.1): Verovio's manifest uses unsafeFlags,
        // which SwiftPM only accepts for revision/branch dependencies.
        .package(url: "https://github.com/rism-digital/verovio.git", revision: "fbe8f4695ab0a123cb096e0cf92354b44f7a2fb8"),
    ],
    targets: [
        // Minimal NDI declarations; libndi.dylib is loaded at runtime (see NDISender).
        .target(name: "CNDI"),
        .target(name: "NotationModel"),
        .target(
            name: "NotationRender",
            dependencies: ["NotationModel", .product(name: "VerovioToolkit", package: "verovio")]
        ),
        .target(name: "ProPresenterKit"),
        // Objective-C shim over SyphonMetalServer, resolved at runtime (scripts/build-syphon.sh builds the framework).
        .target(name: "CSyphonShim", linkerSettings: [.linkedFramework("Metal")]),
        .target(name: "NotationOutput", dependencies: ["CNDI", "CSyphonShim", "NotationModel"]),
        .executableTarget(
            name: "NotationCompanion",
            dependencies: ["NotationModel", "NotationRender", "ProPresenterKit", "NotationOutput"]
        ),
        .executableTarget(name: "notation-tool", dependencies: ["NotationModel", "NotationRender", "NotationOutput"]),
        .testTarget(name: "NotationModelTests", dependencies: ["NotationModel"]),
        .testTarget(name: "ProPresenterKitTests", dependencies: ["ProPresenterKit"]),
    ],
    swiftLanguageModes: [.v5]
)
