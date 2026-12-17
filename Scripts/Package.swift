// swift-tools-version: 6.2
import PackageDescription

// SwiftRip's release, update and validation scripts. Run them through
// Scripts/swiftrip-script, which builds this package with the selected Xcode.
let package = Package(
    name: "SwiftRipScripts",
    platforms: [.macOS("27.0")],
    products: [
        .executable(name: "swiftrip-script", targets: ["swiftrip-script"])
    ],
    targets: [
        .target(name: "SwiftRipScriptsCore"),
        .executableTarget(
            name: "swiftrip-script",
            dependencies: ["SwiftRipScriptsCore"]
        ),
        .testTarget(
            name: "SwiftRipScriptsCoreTests",
            dependencies: ["SwiftRipScriptsCore"]
        )
    ],
    swiftLanguageModes: [.v6]
)
