// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ClashWorkbenchUI",
    platforms: [.macOS(.v13)],
    products: [.library(name: "WorkbenchUI", type: .static, targets: ["WorkbenchUI", "WorkbenchRuntime"])],
    targets: [
        .target(name: "WorkbenchRuntime"),
        .target(
            name: "WorkbenchUI",
            dependencies: ["WorkbenchRuntime"],
            exclude: ["Assets/CatIcon.png"],
            resources: [.copy("Assets/BrandIcons"), .copy("Assets/WorldLand.json")]
        ),
        .testTarget(name: "WorkbenchUITests", dependencies: ["WorkbenchUI"])
    ]
)
