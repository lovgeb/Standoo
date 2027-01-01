// swift-tools-version: 5.10
import PackageDescription

var products: [Product] = [
    .library(
        name: "StandooCore",
        targets: ["StandooCore"]
    )
]

var targets: [Target] = [
    .target(
        name: "StandooCore",
        dependencies: [],
        path: "Sources/StandooCore"
    ),
    .testTarget(
        name: "StandooCoreTests",
        dependencies: ["StandooCore"],
        path: "Tests/StandooCoreTests"
    )
]

#if os(macOS)
    products.append(
        .executable(
            name: "StandooApp",
            targets: ["StandooApp"]
        )
    )
    targets.append(
        .executableTarget(
            name: "StandooApp",
            dependencies: ["StandooCore"],
            path: "Sources/StandooApp"
        )
    )
#endif

let package = Package(
    name: "Standoo",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: products,
    targets: targets
)
