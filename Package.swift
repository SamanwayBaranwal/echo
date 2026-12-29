// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Echo",
    platforms: [.macOS("26.0")],
    targets: [
        .systemLibrary(name: "CTinyASR", path: "Vendor/tinyasr/include"),
        .binaryTarget(name: "whisper", path: "Vendor/whisper/whisper.xcframework"),
        .target(name: "FlowCore", dependencies: ["CTinyASR", "whisper"],
                linkerSettings: [.unsafeFlags(["-LVendor/tinyasr/lib"])]),
        .target(name: "FlowUI", dependencies: ["FlowCore"]),
        .executableTarget(name: "Echo", dependencies: ["FlowUI"]),
        .executableTarget(name: "echo-check", dependencies: ["FlowCore", "FlowUI"]),
    ]
)
