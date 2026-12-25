// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Concha",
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
            name: "ConchaKit",
            path: "Sources/ConchaKit"
        ),
        .executableTarget(
            name: "Concha",
            dependencies: [
                "ConchaKit",
                .product(name: "SwiftTerm", package: "SwiftTerm")
            ],
            path: "Sources/Concha"
        ),
        .testTarget(
            name: "ConchaKitTests",
            dependencies: ["ConchaKit"],
            path: "Tests/ConchaKitTests"
        )
    ]
)
