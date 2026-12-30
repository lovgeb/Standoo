// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Standoo",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "StandooCore",
            targets: ["StandooCore"]
        ),
        .executable(
            name: "StandooApp",
            targets: ["StandooApp"]
        )
    ],
    targets: [
        .target(
            name: "StandooCore",
            dependencies: [],
            path: "Sources/StandooCore"
        ),
        .executableTarget(
            name: "StandooApp",
            dependencies: ["StandooCore"],
            path: "Sources/StandooApp"
        ),
        .testTarget(
            name: "StandooCoreTests",
            dependencies: ["StandooCore"],
            path: "Tests/StandooCoreTests"
        )
    ]
)
