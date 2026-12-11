// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "EverythingShortcut",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "EverythingShortcut", targets: ["EverythingShortcut"]),
        .executable(name: "es-dev", targets: ["es-dev"]),
        .library(name: "EverythingShortcutApp", targets: ["EverythingShortcutApp"]),
        .library(name: "Diagnostics", targets: ["Diagnostics"]),
    ],
    targets: [
        // Imports nothing beyond the Swift standard library, so the core cannot reach AppKit, AX or Carbon.
        .target(name: "HintCore"),
        // Live desktop reads with no AX, shared so the app and es-dev see the same window stack.
        .target(name: "Desktop", dependencies: ["HintCore"]),
        .target(name: "AutomationWire", dependencies: ["HintCore"]),
        // The hint badge's look and the icons drawn from it, shared so es-dev renders the bundle's icon.
        .target(name: "Badge", dependencies: ["HintCore"]),
        // The usage event schema and the sink protocol. No transport, so a source build sends nothing.
        .target(name: "Diagnostics", dependencies: ["HintCore"]),
        // The whole app behind one entry point, so the official build can link it with its own sink.
        .target(
            name: "EverythingShortcutApp",
            dependencies: ["HintCore", "Desktop", "AutomationWire", "Badge", "Diagnostics"],
            linkerSettings: [.linkedFramework("Carbon"), .linkedFramework("ApplicationServices")]
        ),
        .executableTarget(name: "EverythingShortcut", dependencies: ["EverythingShortcutApp"]),
        // Developer tool for an untrusted shell: the window dump, the fixture, the e2e driver, and the app icon.
        .executableTarget(name: "es-dev", dependencies: ["HintCore", "Desktop", "AutomationWire", "Badge"]),
        .testTarget(name: "HintCoreTests", dependencies: ["HintCore"]),
        .testTarget(name: "AutomationWireTests", dependencies: ["AutomationWire", "HintCore"], exclude: ["Golden"]),
        .testTarget(name: "DiagnosticsTests", dependencies: ["Diagnostics", "HintCore"]),
        .testTarget(name: "BadgeTests", dependencies: ["Badge", "HintCore"]),
    ]
)
