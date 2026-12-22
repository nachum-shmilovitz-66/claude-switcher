// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ClaudeSwitcher",
    platforms: [.macOS(.v13)],
    targets: [
        // Accounts, profile folders, process arguments and link rules. No AppKit, fully tested.
        .target(name: "SwitcherCore"),
        // The menu-bar app: starts, focuses and quits Claude copies, and routes sign-in links.
        .executableTarget(name: "ClaudeSwitcher", dependencies: ["SwitcherCore"]),
        .testTarget(name: "SwitcherCoreTests", dependencies: ["SwitcherCore"]),
    ],
    swiftLanguageModes: [.v5]
)
