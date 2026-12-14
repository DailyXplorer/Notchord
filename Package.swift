// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Notchord",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "NotchordCore", targets: ["NotchordCore"]),
        .executable(name: "Notchord", targets: ["Notchord"])
    ],
    targets: [
        // Keep the model, bridge protocol, and panel state independent of AppKit so tests can run
        // without launching the app.
        .target(
            name: "NotchordCore",
            path: "Sources/NotchordCore"
        ),
        .executableTarget(
            name: "Notchord",
            dependencies: ["NotchordCore"],
            // scripts/build-app.sh packages the fonts and icons and builds the bridge separately.
            // Perl loads the bridge at runtime, so the app does not link against it.
            path: "Sources/Notchord",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "NotchordCoreTests",
            dependencies: ["NotchordCore"],
            path: "Tests/NotchordCoreTests"
        ),
        // Send mouse events to the app's views in a window owned by the test process.
        .testTarget(
            name: "NotchordTests",
            dependencies: ["Notchord", "NotchordCore"],
            path: "Tests/NotchordTests"
        )
    ]
)
