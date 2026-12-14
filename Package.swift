// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SonosController",
    platforms: [
        .macOS("14.4")
    ],
    products: [
        .library(
            name: "SonosKit",
            targets: ["SonosKit"]
        ),
        .executable(
            name: "SonosControllerApp",
            targets: ["SonosControllerApp"]
        )
    ],
    targets: [
        .target(
            name: "SonosKit",
            dependencies: [],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "SonosControllerApp",
            dependencies: ["SonosKit"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "SonosKitTests",
            dependencies: ["SonosKit"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)

