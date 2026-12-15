// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DockDock",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "DockDockCore", targets: ["DockDockCore"]),
        .executable(name: "DockDock", targets: ["DockDock"])
    ],
    targets: [
        .target(
            name: "DockDockCore",
            path: "Sources/DockDockCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "DockDock",
            dependencies: ["DockDockCore"],
            path: "Sources/DockDockApp"
        ),
        .testTarget(
            name: "DockDockTests",
            dependencies: ["DockDockCore"],
            path: "Tests/DockDockTests"
        )
    ]
)
