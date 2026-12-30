// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SwitchCLO",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "SwitchCLOCore"),
        .executableTarget(name: "SwitchCLO", dependencies: ["SwitchCLOCore"]),
        .executableTarget(name: "switchclo-hook", dependencies: ["SwitchCLOCore"]),
        .testTarget(name: "SwitchCLOCoreTests", dependencies: ["SwitchCLOCore"]),
        .testTarget(name: "SwitchCLOTests", dependencies: ["SwitchCLO", "SwitchCLOCore"]),
    ]
)
