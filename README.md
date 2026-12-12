# OpenBetterDisplay

**macOS 14+ · SwiftUI + AppKit · MIT · 0.1.0 preview**

在菜单栏调节显示器，在原生窗口配置多屏工作区。界面为简体中文。代码只依赖苹果系统框架。

Adjust displays from the menu bar and arrange desktops in a native macOS window. The interface is in Simplified Chinese. The app uses Apple frameworks only.

独立开源项目，与 BetterDisplay 及其开发者没有隶属关系。以 [BetterDisplay 5.3.3](https://github.com/waydabber/BetterDisplay) 为功能对照。当前版本尚未覆盖全部功能。

This independent project has no affiliation with BetterDisplay or its developer. [BetterDisplay 5.3.3](https://github.com/waydabber/BetterDisplay) is the comparison target. Feature parity is incomplete.

## 安装与构建 / Install and build

[预览版下载 / Preview downloads](https://github.com/jrenc2002/OpenBetterDisplay/releases) · [性能测试 / Benchmarks](Benchmarks/README.md) · [MIT 许可 / License](LICENSE)

预览包使用临时签名，未通过苹果公证。系统若拒绝打开，请在本机从源码构建。使用带 macOS 14 或更新版本 SDK 的 Xcode。开发环境已验证 Swift 6.4.2。

The preview uses ad hoc signing and has no Apple notarization. If macOS blocks it, build locally from source. Use Xcode with the macOS 14 SDK or later. Development was tested with Swift 6.4.2.

```sh
git clone https://github.com/jrenc2002/OpenBetterDisplay.git
cd OpenBetterDisplay
swift test
bash Packaging/build.sh
open dist/OpenBetterDisplay.app
```

运行 `bash Packaging/build.sh --universal` 可生成兼容 Apple 芯片和 Intel 的程序包。输出目录为 `dist/universal/`。

Run `bash Packaging/build.sh --universal` to build for Apple silicon and Intel. Output goes to `dist/universal/`.

## 使用 / Using the app

| 入口 / View | 中文 | English |
|---|---|---|
| 菜单栏 / Menu bar | 切换屏幕、调节亮度和音量、选择常用模式。关闭主窗口后仍可用。 | Pick a screen, change brightness and volume, or select a favorite mode. The controls stay available after the main window closes. |
| 概览 / Overview | 选择系统列出的标准或 HiDPI 模式、刷新率。星标保存当前组合。新模式 15 秒内未确认会还原。 | Choose a macOS standard or HiDPI mode and refresh rate. Star the current combination. Unconfirmed mode changes revert after 15 seconds. |
| 硬件 / Hardware | 按能力调节苹果背光。兼容外接屏可通过 DDC/CI 调节亮度、对比度、音量、静音和输入源。 | Control Apple backlights where supported. Compatible DDC/CI monitors expose brightness, contrast, volume, mute and input selection. |
| 色彩 / Color | 软件调暗、相对色温、伽马、对比度和 RGB 增益。可切换 ICC 配置。概览支持多屏软件亮度同步。 | Software dimming, relative warmth, gamma, contrast, RGB gains and ICC profiles. Join a software brightness group in Overview. |
| 高级 / Advanced | 检测 HDR、旋转、参考模式和临时断开能力。只剩一块实体屏时禁止断开。 | Check support for HDR, rotation, reference modes and temporary disconnection. The last physical display stays connected. |
| 诊断 / Diagnostics | 查看、校验和导出 EDID。可生成自定义 HiDPI 覆盖文件，不自动安装。 | Inspect, validate and export EDID. Generate a custom HiDPI override file for manual review. |
| 排列与镜像 / Layout | 拖动吸附、设主屏、镜像和保存布局。确认后保留到注销。 | Snap display edges, set the primary screen, mirror and save layouts. Confirmed changes last until logout. |
| 虚拟显示器 / Virtual displays | 定义逻辑尺寸、HiDPI 和刷新率。可选启动时重新连接。 | Configure logical size, HiDPI and refresh rate. Optionally reconnect at launch. |
| 画中画与串流 / Picture in picture | 选择屏幕或窗口。输出到浮窗或另一块屏幕。可旋转、翻转、调色或加载三维色表。 | Show one screen or window in a floating panel or on another display. Rotate, flip, adjust colors or import a 3D .cube LUT. |
| 声音 / Audio | 切换默认输出，按设备能力调节音量、静音和左右平衡。 | Select the default output and adjust volume, mute or stereo balance when supported. |
| 局域网设备 / Network | 手动连接 Yamaha Extended Control v1 主区或 Philips JointSpace v1。后者仅支持音量和静音。 | Connect manually to a Yamaha Extended Control v1 main zone or a Philips JointSpace v1 TV. Philips controls cover volume and mute. |
| 快捷键与启动 / Shortcuts | 自定全局快捷键、屏幕提示和登录启动。 | Configure global hotkeys, feedback overlays and login launch. |

**恢复 / Recovery**

- 按 ⌥⌘0 取消未确认的分辨率切换，并撤销临时调光与色彩调节。正常退出也会还原。硬件值和用户选定的 ICC 由设备或系统保留。
- 切换输入源会中断当前画面。请先确认能通过显示器按键切回。两款工具同时控制同一屏幕会互相覆盖。
- Press ⌥⌘0 to cancel a pending resolution change and clear temporary dimming and color adjustments. Normal exit does the same. Hardware values and selected ICC profiles persist.
- Switching input can interrupt the picture. Check how to switch back using the monitor buttons first. Two utilities controlling one monitor can overwrite each other's changes.

## 自动化 / Automation

```sh
app=dist/OpenBetterDisplay.app/Contents/MacOS/OpenBetterDisplay
"$app" --help
"$app" --cli list
"$app" get -resolution
"$app" --cli modes DISPLAY
"$app" --cli hardware DISPLAY
```

用列表里的显示器编号或 UUID 替换 `DISPLAY`。只有显式 `--cli set` 会写硬件。写入后请再次读取确认。以 `--mcp` 启动本地标准输入输出服务，提供四个只读工具。

Replace `DISPLAY` with the ID or UUID from the list. Only explicit `--cli set` commands write hardware values. Read back to verify. Launch with `--mcp` for four read-only tools over local standard I/O.

`list_displays` · `list_modes` · `get_hardware` · `get_edid`

## 权限与边界 / Permissions and limitations

- 读取画中画来源时才请求录屏权限。视频帧只在内存中传递。串流为本地单路视频，不含声音。EDID 可含硬件序列号，公开分享前请检查。
- 网络面板只向手动指定的私网地址发送明文 HTTP 指令。仅在可信局域网内使用。
- 部分硬件和虚拟屏功能依赖非公开系统接口。系统升级、转接器和显示器固件会影响可用性。
- 尚缺实体屏任意连续 HiDPI 缩放、系统级覆盖安装、XDR 超亮、全桌面三维色表、HDMI-CEC、完整电视协议、软件音频增强、复杂自动化与多语言界面等功能。
- Reading capture sources requests screen recording access. Frames stay in memory. Local streaming supports one video source without audio. EDID can contain serial numbers. Review before sharing.
- The network panel sends plaintext HTTP commands only to a manually entered private address. Use a trusted LAN.
- Some hardware and virtual display features depend on private system APIs. Compatibility varies by OS, adapter and monitor firmware.
- Remaining gaps include arbitrary continuous HiDPI scaling on physical displays, system override installation, XDR brightness expansion, desktop-wide 3D LUTs, HDMI-CEC, broader TV protocols, software audio effects, advanced automation and localization.
