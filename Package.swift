// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TranscribeMe",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "TranscribeMe", targets: ["TranscribeMe"])
    ],
    targets: [
        .executableTarget(
            name: "TranscribeMe",
            dependencies: [],
            path: "TranscribeMe/Sources",
            resources: [
                .process("../Resources/Info.plist")
            ],
            swiftSettings: [
                .define("DEBUG", .when(configuration: .debug))
            ]
        ),
        .testTarget(
            name: "TranscribeMeTests",
            dependencies: ["TranscribeMe"],
            path: "Tests/TranscribeMeTests"
        )
    ]
)
