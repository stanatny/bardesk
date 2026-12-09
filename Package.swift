// swift-tools-version:5.9
// bardesk — macOS 长条副屏监控桌面
import PackageDescription

let package = Package(
    name: "bardesk",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        // 极简 C 桥接：AppleSMC 80 字节结构体读写、IOHID 温度客户端私有符号声明与调试截图垫片（零第三方依赖）
        .target(
            name: "CBridge",
            path: "Sources/CBridge"
        ),
        .executableTarget(
            name: "bardesk",
            dependencies: ["CBridge"],
            path: "Sources/bardesk",
            resources: [
                .copy("Resources")
            ]
        ),
        .testTarget(
            name: "bardeskTests",
            dependencies: ["bardesk"],
            path: "Tests/bardeskTests"
        )
    ]
)
