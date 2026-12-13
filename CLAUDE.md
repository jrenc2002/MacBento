# MacBento - macOS 原生常用工具集
Swift 5.9 + SwiftUI + AppKit + App Intents + Core Graphics + Metal + CryptoKit + Core Audio + C

<directory>
.trae/ - 为 TRAE 指定开发流程和中英双语提交格式。见[规则清单](.trae/CLAUDE.md)。
Sources/ - 原生工具、本机图片转换、窗口分屏与设备控制。单独编译虚拟屏桥接和实时音频。
Tests/ - 独立验证工具行为、窗口几何、显示模式、配置和硬件协议。
Packaging/ - 绘制 MacBento 图标，提取苹果快捷指令动作，组装并验证 macOS 程序包。直发版从同一份通用 ZIP 制作拖放安装的 DMG。检查签名、录音权限与公证票据。
Benchmarks/ - 对比主进程资源、分辨率查询与本地会话的主屏模式读取时间。单独测量显示模式搜索、搜索框解析、活动监控开关、模拟进程列表与进程详情、图片取色、图片导出与离线双声道渲染。
</directory>
<config>
Package.swift - 定义 MacBento、VirtualBridge、AudioDSP 和 MacBentoTests 四个目标。新增应用模块时同步更新 appMaps，避免文档进入编译输入。
README.md - 说明平台、功能边界和使用方法。
LICENSE - MIT 开源条款。
.gitignore - 排除本地编译结果、签名和机密文件。
</config>

系统调用集中在各功能目录。界面只展示探测到的状态。
无法读取设备时保留未知状态。禁止用默认读数代替真实数据。
