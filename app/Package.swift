// swift-tools-version: 5.10
import Foundation
import PackageDescription

let packageDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let rustLibDir = URL(fileURLWithPath: packageDir)
    .deletingLastPathComponent()
    .appendingPathComponent("core/target/release")
    .path

let package = Package(
    name: "Beam",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "beam", targets: ["Beam"])
    ],
    targets: [
        .systemLibrary(
            name: "CBeamCore",
            path: "Sources/CBeamCore"
        ),
        .executableTarget(
            name: "Beam",
            dependencies: ["CBeamCore"],
            path: "Sources/Beam",
            linkerSettings: [
                .unsafeFlags(["-L\(rustLibDir)", "-lbeam_core"]),
                .linkedFramework("Cocoa"),
                .linkedFramework("Carbon"),
                .linkedFramework("EventKit"),
                .linkedFramework("CoreWLAN"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Security"),
                .linkedFramework("CoreImage"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedLibrary("sqlite3"),
            ]
        ),
    ]
)
