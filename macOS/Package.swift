// swift-tools-version: 5.10
import PackageDescription
import Foundation

let prefix = ProcessInfo.processInfo.environment["MPV_PREFIX"] ?? "/opt/homebrew/opt/mpv"
let package = Package(
    name: "Vylmo",
    platforms: [.macOS("15.0")],
    targets: [
        .target(name: "MPVBridge",
                cSettings: [.unsafeFlags(["-I" + prefix + "/include"])],
                linkerSettings: [.linkedFramework("OpenGL"),
                                 .unsafeFlags(["-L" + prefix + "/lib", "-lmpv"])]),
        .executableTarget(name: "PlayerApp", dependencies: ["MPVBridge"])
    ]
)
