// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "OpenPane",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "OpenPane", targets: ["OpenPane"])
    ],
    targets: [
        .executableTarget(
            name: "OpenPane",
            path: "Sources/OpenPane",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Quartz"),
                .linkedFramework("PDFKit"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .testTarget(
            name: "OpenPaneTests",
            dependencies: ["OpenPane"],
            path: "Tests/OpenPaneTests"
        )
    ]
)
