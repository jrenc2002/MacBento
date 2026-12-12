// swift-tools-version: 5.9
/**
 * [INPUT]: 使用 macOS 14.2 SDK 以上的系统框架，保留 macOS 14.0 最低部署版本。
 * [OUTPUT]: 生成 MacBento 与 XCTest 测试包。
 * [POS]: SwiftPM 构建入口。隔离虚拟屏的 Objective-C 接口与实时音频的 C 回调。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import PackageDescription
import Foundation

func documentation(_ directory: String) -> [String] {
    let base = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(directory)
    return FileManager.default.enumerator(atPath: base.path)?.compactMap {
        ($0 as? String).flatMap { $0.hasSuffix(".md") ? $0 : nil }
    } ?? []
}

let package = Package(
    name: "MacBento",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "AudioDSP", exclude: documentation("Sources/AudioDSP"), publicHeadersPath: "include"),
        .target(name: "VirtualBridge", exclude: documentation("Sources/VirtualBridge"), publicHeadersPath: "include"),
        .executableTarget(name: "MacBento", dependencies: ["VirtualBridge", "AudioDSP"],
                          exclude: documentation("Sources/MacBento")),
        .testTarget(name: "MacBentoTests", dependencies: ["MacBento", "AudioDSP"],
                    exclude: documentation("Tests/MacBentoTests"))
    ]
)
