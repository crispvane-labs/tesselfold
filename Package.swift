// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tesselfold",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "Tesselfold",
            targets: ["Tesselfold"]
        )
    ],
    targets: [
        .executableTarget(
            name: "Tesselfold",
            path: "Sources/Tesselfold",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
