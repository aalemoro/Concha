// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Deskterm",
    platforms: [
        .macOS(.v14)
    ],
    dependencies: [
        // L'emulatore di terminale (VT100/xterm completo). Unica dipendenza.
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.21.0")
    ],
    targets: [
        // Logica pura, senza AppKit: griglia dei widget, timer di inattività,
        // modello della "pioggia". È la parte coperta dai test.
        .target(
            name: "DesktermKit",
            path: "Sources/DesktermKit"
        ),
        .executableTarget(
            name: "Deskterm",
            dependencies: [
                "DesktermKit",
                .product(name: "SwiftTerm", package: "SwiftTerm")
            ],
            path: "Sources/Deskterm"
        ),
        .testTarget(
            name: "DesktermKitTests",
            dependencies: ["DesktermKit"],
            path: "Tests/DesktermKitTests"
        )
    ]
)
