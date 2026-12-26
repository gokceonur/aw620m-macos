// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AW620M",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AW620MKit", targets: ["AW620MKit"]),
        .executable(name: "AW620M", targets: ["AW620M"]),
        .executable(name: "hidprobe", targets: ["hidprobe"]),
    ],
    targets: [
        .target(
            name: "AW620MKit",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(
            name: "AW620M",
            dependencies: ["AW620MKit"],
            linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("ServiceManagement")]
        ),
        .executableTarget(
            name: "hidprobe",
            dependencies: ["AW620MKit"]
        ),
        .testTarget(
            name: "AW620MKitTests",
            dependencies: ["AW620MKit"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "AW620MTests",
            dependencies: ["AW620M", "AW620MKit"]
        ),
    ]
)
