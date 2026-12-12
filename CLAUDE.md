# MacBento - macOS 原生常用工具集
Swift 5.9 + SwiftUI + AppKit + CoreGraphics + CryptoKit

<directory>
.trae/ - 为 TRAE 指定开发流程和中英双语提交格式。见[规则清单](.trae/CLAUDE.md)。
Sources/ - 应用实现与系统桥接，按显示能力分区。
Tests/ - 独立验证显示模式、配置和硬件协议。
Packaging/ - 绘制 MacBento 图标，组装并验证 macOS 程序包。
Benchmarks/ - 同步采样两个主进程的 CPU、内存、唤醒和磁盘读写。
</directory>
<config>
Package.swift - 定义 MacBento 应用、虚拟屏桥接和单元测试三个构建目标。
README.md - 说明平台、功能边界和使用方法。
LICENSE - MIT 开源条款。
.gitignore - 排除本地编译结果、签名和机密文件。
</config>

系统调用集中在各功能目录。界面只展示探测到的状态。
无法读取设备时保留未知状态。禁止用默认读数代替真实数据。
