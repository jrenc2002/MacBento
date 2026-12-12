# OpenBetterDisplay

**macOS 14+ · SwiftUI + AppKit · MIT · 0.2.0 preview**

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
| 菜单栏 / Menu bar | 点击图标调节亮度、音量和缩放。右键打开工具。可选仅在菜单栏启动。 | Click for brightness, volume and scaling. Right-click for tools. Menu-bar-only startup is optional. |
| 内建显示屏 / Built-in display | 开盖后选择已断开的内建屏，点击“重新连接”。镜像时可从这里进入排列设置。 | With the lid open, select the disconnected built-in panel and choose 重新连接 (Reconnect). Mirrored panels link to Layout. |
| 概览 / Overview | 滑块按同一宽高比缩放。下拉菜单保留全部系统模式。选定刷新率后可收藏。未确认的变更在 15 秒后还原。 | The slider keeps the aspect ratio. The picker lists all available modes. Star a mode and refresh rate together. Unconfirmed changes revert after 15 seconds. |
| 硬件 / Hardware | 控制苹果背光。兼容 DDC/CI 的屏幕可调亮度、对比度、音量、静音、输入源、RGB 增益和黑电平。 | Adjust Apple backlights. Compatible DDC/CI monitors expose brightness, contrast, audio, inputs, RGB gains and black levels. |
| 色彩 / Color | 调暗画面，调整相对色温、伽马、对比度和 RGB 增益。可用色相、饱和度和三维色表生成 ICC 色彩配置，试用 15 秒。 | Dim screens, adjust warmth, gamma, contrast and RGB gains. Generate an ICC profile from hue, saturation and a 3D LUT and preview it for 15 seconds. |
| 高级 / Advanced | 按设备能力控制 HDR、旋转、参考模式和临时断开。保留最后一台实体屏。信号页区分当前时序和候选色彩格式。 | Control HDR, rotation, reference modes and temporary disconnection where supported. The last physical screen stays connected. Signal diagnostics separate current timing from candidate formats. |
| 诊断 / Diagnostics | 查看、校验和导出 EDID 屏幕识别数据。可生成自定义 HiDPI 覆盖文件，需手动检查。 | Inspect, validate and export EDID. Generate custom HiDPI override files for manual review. |
| 排列与镜像 / Layout | 拖动吸附、设主屏、镜像和保存布局。可选唤醒或重连时试用匹配的布局。按住 ⌥ 启动可停用布局保护。 | Snap edges, choose the main screen, mirror and save layouts. Optionally preview matching layouts on wake or reconnection. Hold Option at launch to disable protection. |
| 显示器组 / Groups | 指定来源屏、跟随屏和同步项。按屏幕物理宽度匹配界面大小。 | Choose which displays drive changes, which follow and which controls sync. Match physical interface sizes across displays. |
| 虚拟显示器 / Virtual displays | 使用比例预设、自动缩放或自定模式。每台虚拟屏可设置多种分辨率和刷新率。可选启动时重连。 | Use aspect presets, automatic scaling or custom modes. Configure multiple resolutions and refresh rates per virtual screen. Optionally reconnect at launch. |
| 画中画与串流 / Picture in picture | 选择屏幕、窗口或同屏窗口组。多个浮窗与全屏输出可独立调色、旋转、翻转或加载三维色表。 | Choose a display, a window or a group of windows on one display. Apply colors, rotation, mirroring or a 3D LUT independently to floating or full-screen outputs. |
| 声音 / Audio | 切换默认输出，按设备能力调节音量、静音和左右平衡。 | Select the default output and adjust volume, mute or stereo balance when supported. |
| 局域网设备 / Network | 支持 Yamaha Extended Control v1 主区和 Philips JointSpace v1。可配对兼容的 LG webOS 和三星 Tizen 电视。 | Control Yamaha Extended Control v1 main zones and Philips JointSpace v1 TVs. Pair compatible LG webOS and Samsung Tizen TVs. |
| 快捷键与启动 / Shortcuts | 设置快捷键、屏幕提示、登录启动和启动窗口。 | Configure hotkeys, feedback overlays, login launch and the startup window. |

**内建屏与恢复 / Built-in displays and recovery**

- 应用只在你点“重新连接”后尝试点亮原本离线的内建屏。系统必须仍能识别屏幕。重连会改变桌面布局。应用退出后，系统可撤销此次重连。
- A previously offline panel stays off until you choose Reconnect. macOS must still identify the panel. Reconnection changes the desktop layout and may revert on app exit.

- 按 ⌥⌘0 取消未确认的分辨率切换，并撤销临时调光与色彩调节。正常退出也会还原。硬件值和用户选定的 ICC 由设备或系统保留。
- 切换输入源会中断当前画面。请先确认能通过显示器按键切回。两款工具同时控制同一屏幕会互相覆盖。
- Press ⌥⌘0 to cancel a pending resolution change and clear temporary dimming and color adjustments. Normal exit does the same. Hardware values and selected ICC profiles persist.
- Switching input can interrupt the picture. Check how to switch back using the monitor buttons first. Two utilities controlling one monitor can overwrite each other's changes.

## 自动化 / Automation

```sh
app=dist/OpenBetterDisplay.app/Contents/MacOS/OpenBetterDisplay
"$app" --help
"$app" --cli list
"$app" get -resolution -hiDPI -refreshRate
"$app" --cli modes DISPLAY
"$app" --cli hardware DISPLAY
```

用列表里的显示器编号或 UUID 替换 `DISPLAY`。`--cli set` 和 `set` 可以写入单台设备的硬件值。写入后请再次读取确认。以 `--mcp` 启动本地标准输入输出服务，提供四个只读工具。

Replace `DISPLAY` with the ID or UUID from the list. Both `--cli set` and `set` can write a single device setting. Read back to verify. Launch with `--mcp` for four read-only tools over local standard I/O.

`list_displays` · `list_modes` · `get_hardware` · `get_edid`

[命令参数与示例 / Command reference and examples](Sources/OpenBetterDisplay/Commands/README.md)

## 权限与边界 / Permissions and limitations

- 读取画中画来源时才请求录屏权限。视频帧只在内存中传递。本地串流支持多路视频，不含声音。相同采集参数可复用画面。EDID 可含硬件序列号，公开分享前请检查。
- 仅连接手动指定的私网地址。Yamaha 与 Philips 使用明文 HTTP。LG 与三星默认验证加密连接，旧设备可手动选择明文。配对凭据保存在系统钥匙串。仅在可信局域网内使用。
- ICC 生成只支持矩阵型 RGB 配置。绕过 ColorSync 的应用和部分 HDR 画面不会应用这类调整。
- 部分硬件和虚拟屏功能依赖非公开系统接口。系统升级、转接器和显示器固件会影响可用性。
- 尚缺实体屏任意连续 HiDPI 缩放、系统级覆盖安装、XDR 超亮、强制切换信号色彩格式、全桌面三维色表、HDMI-CEC、完整电视协议、软件音频增强、复杂自动化与多语言界面等功能。
- Reading capture sources requests screen recording access. Frames stay in memory. Local video outputs can share matching captures. Streaming carries no audio. EDID can contain serial numbers. Review before sharing.
- Only manually entered private addresses are used. Yamaha and Philips use plain HTTP. LG and Samsung default to verified encrypted connections, with an optional plaintext mode for legacy devices. Pairing credentials use Keychain. Use a trusted LAN.
- ICC generation requires a matrix RGB profile. Apps bypassing ColorSync and some HDR content skip these adjustments.
- Some hardware and virtual display features depend on private system APIs. Compatibility varies by OS, adapter and monitor firmware.
- Remaining gaps include arbitrary continuous HiDPI scaling on physical displays, system override installation, XDR brightness expansion, forced signal color formats, desktop-wide 3D LUTs, HDMI-CEC, broader TV protocols, software audio effects, advanced automation and localization.

## 实机测试 / Live test

默认测试不切换屏幕。下列命令会短暂增加一个虚拟桌面。它核对屏幕身份，再切换和还原 HiDPI 模式，最后断开虚拟屏。桌面排列会短暂变化。

The default tests leave display modes alone. The command below briefly adds a virtual desktop. It checks its identity, switches and restores HiDPI modes and disconnects it. Desktop layout changes temporarily.

```sh
OBD_TEST_VIRTUAL=1 swift test --filter LiveVirtualTests
```
