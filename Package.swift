// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ResourceGuard",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ResourceGuard", targets: ["ResourceGuard"])
    ],
    targets: [
        .target(
            name: "ResourceGuardCore",
            linkerSettings: [
                .linkedLibrary("proc")
            ]
        ),
        .executableTarget(
            name: "ResourceGuard",
            dependencies: ["ResourceGuardCore"]
        ),
        .testTarget(
            name: "ResourceGuardTests",
            dependencies: ["ResourceGuardCore"]
        )
    ]
)
