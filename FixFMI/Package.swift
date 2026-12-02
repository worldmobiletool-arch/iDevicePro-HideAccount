// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "iDeviceProFixFMI",
    platforms: [
        .iOS("26.0"),
    ],
    products: [
        .library(
            name: "iDeviceProFixFMI",
            targets: ["iDeviceProFixFMI"]
        ),
    ],
    dependencies: [
        .package(path: "Vendor"),
    ],
    targets: [
        .target(
            name: "iDeviceProFixFMI",
            dependencies: [
                .product(name: "Minimuxer", package: "Vendor"),
                .product(name: "AirliftFFI", package: "Vendor"),
            ],
            path: ".",
            exclude: [
                "layout",
                "scripts",
                ".github",
                "Vendor",
                "build",
            ],
            sources: ["Nugget"],
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
    ]
)
