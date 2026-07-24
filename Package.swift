// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Multaitask",
    platforms: [
        .macOS(.v13)
    ],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", branch: "main")
    ],
    targets: [
        .executableTarget(
            name: "Multaitask",
            dependencies: [
                .product(name: "SwiftTerm", package: "SwiftTerm")
            ],
            resources: [
                .copy("Resources/AppIcon.png")
            ]
        )
    ]
)
