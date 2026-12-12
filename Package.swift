// swift-tools-version: 5.9
/**
 * [INPUT]: 使用 macOS 14.2 SDK 以上的系统框架，保留 macOS 14.0 最低部署版本。按模块显式排除文档。
 * [OUTPUT]: 生成 MacBento 与 XCTest 测试包。
 * [POS]: SwiftPM 构建入口。隔离虚拟屏的 Objective-C 接口与实时音频的 C 回调。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import PackageDescription

// SwiftPM 缓存清单，新增文件不会使目录遍历的旧结果失效。
let appMaps = [
    "Activity", "Advanced", "Audio", "Capture", "Color", "Commands", "Diagnostics", "Displays",
    "Groups", "Hardware", "Images", "Interface", "Launcher", "Layout", "Network", "Pixel", "Power",
    "Shortcuts", "Streaming", "TextScan", "Tiling", "Virtual"
].map { $0 + "/CLAUDE.md" }
let bridgeMaps = ["CLAUDE.md", "include/CLAUDE.md"]

let package = Package(
    name: "MacBento",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "AudioDSP", exclude: bridgeMaps, publicHeadersPath: "include"),
        .target(name: "VirtualBridge", exclude: bridgeMaps, publicHeadersPath: "include"),
        .executableTarget(name: "MacBento", dependencies: ["VirtualBridge", "AudioDSP"],
                          exclude: appMaps + ["CLAUDE.md", "Commands/README.md"]),
        .testTarget(name: "MacBentoTests", dependencies: ["MacBento", "AudioDSP"],
                    exclude: ["CLAUDE.md"])
    ]
)
