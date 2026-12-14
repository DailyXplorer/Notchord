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
        // Logique pure (modèle, protocole du pont, états de l'encoche) : sans
        // AppKit, donc testable sans lancer l'app.
        .target(
            name: "NotchordCore",
            path: "Sources/NotchordCore"
        ),
        .executableTarget(
            name: "Notchord",
            dependencies: ["NotchordCore"],
            // Polices, icônes et pont « now playing » vivent dans le bundle
            // .app (scripts/build-app.sh) : cette cible n'a aucune ressource
            // SwiftPM. Sources/NowPlayingBridge est compilé à part par ce
            // même script, car il est chargé par perl et non lié à l'app.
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
        // Tests d'interface : de vrais évènements souris envoyés à la vraie
        // vue, dans une fenêtre du process de test.
        .testTarget(
            name: "NotchordTests",
            dependencies: ["Notchord", "NotchordCore"],
            path: "Tests/NotchordTests"
        )
    ]
)
