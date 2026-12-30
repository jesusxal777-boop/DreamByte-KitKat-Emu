// swift-tools-version:5.7
import PackageDescription

// Núcleo del emulador (intérprete Dalvik + API Android simulada).
// La app iOS se construye con DreamByteKitKatEmu.xcodeproj, que compila
// estas mismas fuentes en el módulo de la app.
let package = Package(
    name: "DreamByteKitKatEmu",
    platforms: [
        .macOS(.v12),
        .iOS(.v15)
    ],
    targets: [
        .target(
            name: "KitKatCore",
            path: "Sources/KitKatCore"
        ),
        .testTarget(
            name: "KitKatCoreTests",
            dependencies: ["KitKatCore"],
            path: "Tests/KitKatCoreTests"
        )
    ]
)
