// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Singer",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "SingerCore", targets: ["SingerCore"]),
        .executable(name: "Singer", targets: ["Singer"])
    ],
    targets: [
        .target(
            name: "SingerCore",
            path: "Sources/SingerCore",
            linkerSettings: [
                .linkedFramework("Network"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "Singer",
            dependencies: ["SingerCore"],
            path: "Sources/Singer",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Charts"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .testTarget(
            name: "SingerTests",
            dependencies: ["SingerCore"],
            path: "Tests/SingerTests"
        )
    ]
)
