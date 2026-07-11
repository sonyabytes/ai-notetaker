// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AINotetaker",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "AINotetaker",
            path: "Sources/AINotetaker",
            linkerSettings: [
                // Embed Info.plist so TCC permission prompts (mic, speech,
                // screen/system-audio capture) carry proper usage descriptions
                // even when running the bare binary via `swift run`.
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Support/Info.plist",
                ])
            ]
        ),
        .testTarget(
            name: "AINotetakerTests",
            dependencies: ["AINotetaker"],
            path: "Tests/AINotetakerTests"
        ),
    ]
)
