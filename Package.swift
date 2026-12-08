// swift-tools-version:5.9
// bardesk — macOS 长条副屏监控桌面
import PackageDescription

let package = Package(
    name: "bardesk",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "bardesk",
            path: "Sources/bardesk",
            resources: [
                .copy("Resources")
            ]
        )
    ]
)
