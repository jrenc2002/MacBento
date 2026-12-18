<p align="center"><img src="Packaging/MacBento.png" width="116" height="116" alt="MacBento"></p>

<h1 align="center">MacBento</h1>
<p align="center">一盒 Mac 常用工具 · Everyday utilities for your Mac</p>

**macOS 14+ · SwiftUI + AppKit · MIT · 0.29.2**

**[免费下载 DMG 安装包 / Download the free DMG](https://github.com/jrenc2002/MacBento/releases/download/v0.29.2/MacBento-universal.dmg)** · [DMG SHA-256](https://github.com/jrenc2002/MacBento/releases/download/v0.29.2/MacBento-universal.dmg.sha256) · [备用 ZIP / ZIP archive](https://github.com/jrenc2002/MacBento/releases/download/v0.29.2/MacBento-universal.zip) · [ZIP SHA-256](https://github.com/jrenc2002/MacBento/releases/download/v0.29.2/MacBento-universal.zip.sha256) · [更新说明 / Release notes](https://github.com/jrenc2002/MacBento/releases/tag/v0.29.2)

MacBento 把常用 Mac 工具放在一个原生应用里。通过菜单栏分屏、截图、录屏和查看电量。也可调节显示器、搜索应用、提取图片文字、生成或识别二维码、在屏幕上取色。界面为简体中文。

MacBento brings everyday Mac utilities together in one native app. Tile windows, capture screenshots, record video and check your battery from the menu bar. Adjust displays, launch apps, recognize text, create or scan QR codes and pick colors. The interface is in Simplified Chinese.

在 macOS 26 及以上，首页搜索框和常用工具使用[液态玻璃](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views)。较早系统沿用原生材质。若要从源码构建玻璃效果，请用 Xcode 26 及以上版本和配套 SDK。

On macOS 26 and later, search and common actions use [Liquid Glass](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views). Earlier versions use native materials. Build with Xcode 26 or later and its matching SDK for the glass effects.

项目原名 OpenBetterDisplay。新版沿用原来的应用标识，保留模拟合盖、收藏、虚拟屏和快捷键设置。切换版本前请先退出旧版，避免两个进程同时控制设备。

Formerly OpenBetterDisplay. MacBento keeps the original bundle identifier to reuse lid preferences, favorites, virtual displays and shortcuts. Quit the older version before switching, so only one process controls your devices.

显示器工具以 [BetterDisplay 5.3.3](https://github.com/waydabber/BetterDisplay) 为功能对照。MacBento 独立开发，尚未覆盖全部功能。

The display tools use [BetterDisplay 5.3.3](https://github.com/waydabber/BetterDisplay) as a reference. MacBento is an independent project. Feature parity is incomplete.

| 窗口微调 / Window adjustments | 进程趋势 / Process trends |
|---|---|
| ![移动、贴边和缩放 / Move, align and resize](Packaging/WindowStep.png) | ![四项趋势与峰值 / Four process charts and peaks](Packaging/ProcessTrend.png) |

| 截图裁剪 / Crop a screenshot | 渲染位深 / Render depth |
|---|---|
| ![可撤销裁剪 / Undoable crops](Packaging/CaptureCrop.png) | ![每通道十位 / Ten bits per channel](Packaging/ModeDepth.png) |

| 参照屏对齐 / Align to Display | 收藏与系统模式 / Favorite and system modes |
|---|---|
| ![贴边对齐与已存布局 / Align screen edges and preview saved layouts](Packaging/LayoutAlignment.png) | ![快速试用和暂不可用的收藏 / Timed previews and unavailable modes](Packaging/ModeQuickPicks.png) |

| 文字与序号 / Labels and steps | 常用颜色 / Named colors |
|---|---|
| ![标记操作顺序 / Number steps in a screenshot](Packaging/AnnotationLabels.png) | ![保存命名色与复制颜色代码 / Save named colors and copy code](Packaging/ColorSwatches.png) |

[查看全部原生界面 / Browse the gallery](Packaging/README.md)

原生界面预览使用示例数据。活动监控页仅在可见时读取进程列表。

These native views use sample data. The Activity panel samples the process list only while visible.

## 安装与构建 / Install and build

[全部版本 / All releases](https://github.com/jrenc2002/MacBento/releases) · [性能测试 / Benchmarks](Benchmarks/README.md) · [MIT 许可 / License](LICENSE)

0.29.2 正式版（构建 34）免费开源。本版修复了内建屏断开后系统清单漏报导致无法恢复、开盖或唤醒后黑屏不重试以及虚拟屏误判问题。DMG 和应用均已用 Developer ID 签名并通过苹果公证。退出旧版，双击打开 DMG，将 MacBento 拖入右侧的“应用程序”（Applications）文件夹。再从“应用程序”打开 MacBento。若下载 ZIP，请先解压。从临时签名的预览版升级后，系统可能要求重新授权。自行构建请用带 macOS 14.2 或更新版本 SDK 的 Xcode。已验证 Swift 6.4.2。

Version 0.29.2 (build 34) is free and open source. This version fixes built-in display recovery when the system list omits a disabled panel, automatic retries after lid open or wake, and stricter virtual display isolation. The DMG and the universal app are Developer ID signed and notarized by Apple. Quit the old version, open the DMG and drag MacBento into the Applications folder on the right. Launch it from Applications. If you downloaded the ZIP, unzip it first. macOS may request permissions again when upgrading from an ad hoc preview. To build locally, use Xcode with the macOS 14.2 SDK or later. Tested with Swift 6.4.2.

```sh
git clone https://github.com/jrenc2002/MacBento.git
cd MacBento
swift test
bash Packaging/build.sh
open dist/MacBento.app
```

运行 `bash Packaging/build.sh --universal` 可生成兼容 Apple 芯片和 Intel 的程序包。输出目录为 `dist/universal/`。打包时仅从发布副本移除调试信息和本地符号，保留原始构建产物。

Run `bash Packaging/build.sh --universal` to build for Apple silicon and Intel. Output goes to `dist/universal/`. Packaging strips debug information and local symbols from the distribution copy only. The original build products remain intact.

发布时设置 `DEVELOPER_ID_APPLICATION`，用钥匙串里的 Developer ID Application 证书签名通用包。苹果公证后给应用附票，重建 ZIP 并更新 SHA-256。用 Python 3.11+ 在虚拟环境中安装 `dmgbuild==2.0.0`。运行 `python Packaging/dmg.py dist/universal`，从该 ZIP 制作签名 DMG。单独公证 DMG 后，运行 `python Packaging/dmg.py dist/universal --staple`。脚本会附票、挂载核对应用和安装链接，并生成 SHA-256。将 DMG、ZIP 和各自的校验文件一起上传到 GitHub。

For distribution, set `DEVELOPER_ID_APPLICATION` to a Developer ID Application identity in your keychain before building the universal app. Notarize and staple the app, rebuild the ZIP and update its SHA-256. Install `dmgbuild==2.0.0` in a Python 3.11+ virtual environment. Run `python Packaging/dmg.py dist/universal` to sign a DMG from that ZIP. Notarize the DMG separately, then run `python Packaging/dmg.py dist/universal --staple` to staple it, check the mounted app and Applications link, and generate its checksum. Upload both formats and both checksums to the GitHub release.

打包时从当前 Xcode 读取 macOS SDK，并单独保留 macOS 14.0 的最低要求。同一工具链可用 `bash Packaging/check-sdk.sh dist/universal/MacBento.app` 复查通用包的每种架构。

Packaging uses the selected Xcode macOS SDK and keeps the deployment target at macOS 14.0. With the same toolchain, run `bash Packaging/check-sdk.sh dist/universal/MacBento.app` to verify both versions for each architecture.

打包使用 Xcode 提取[苹果快捷指令动作](https://developer.apple.com/documentation/appintents/creating-your-first-app-intent)。已验证 Xcode 27.2 和 Swift 6.4.2。若 SwiftPM 没有生成常量清单，或缺少提取工具，脚本会提示此包缺少系统快捷指令。全局键盘快捷键仍可用。

Packaging uses Xcode to extract [App Intents](https://developer.apple.com/documentation/appintents/creating-your-first-app-intent). Tested with Xcode 27.2 and Swift 6.4.2. If SwiftPM lacks constant metadata or the processor is unavailable, the script warns that the app will lack Shortcuts actions. Global keyboard shortcuts remain available.

## 使用 / Using the app

| 入口 / View | 中文 | English |
|---|---|---|
| 快速分屏 / Quick tiling | 右键菜单栏图标，选择分屏位置。支持半屏、四角、三等分、三分之二、居中、铺满、跨屏和还原。 | Right-click the menu bar icon to tile a window. Choose halves, corners, thirds, two thirds, center, maximize, move between displays or restore. |
| 快速启动 / App launcher | 按名称、拼音或首字母搜索本机应用。按方向键选择，回车启动。可收藏或在访达中定位。 | Find local apps by name, pinyin or initials. Use the arrow keys and Return, add favorites or reveal apps in Finder. |
| 屏幕取色 / Color picker | 取色或手填色值。复制 HEX、RGB、HSL、CSS、SwiftUI、AppKit 或 0–1 RGB。最近 12 色仅保留到退出。可在本机命名保存 32 个常用颜色。 | Sample or type a color. Copy HEX, RGB, HSL, CSS, SwiftUI, AppKit or unit RGB. The last 12 colors clear on quit. Save up to 32 named colors locally. |
| 电池状态 / Battery | 右键菜单显示电量和供电来源。详情页显示系统估时、循环次数、健康状况和热状态。缺失读数标为未提供。 | Right-click for charge and power source. The panel shows time estimates, cycles, health and thermal state when available. |
| 活动监控 / Activity | 仅页面可见时读取整机负载、内存、磁盘、网速与进程排行。可暂停、搜索名称或编号，按 CPU、内存或磁盘读写速率排序。 | Read load, memory, disk space, network rates and processes while the page is visible. Pause, filter by name or PID, and sort by CPU, memory, disk reads or disk writes. |
| 截屏与录屏 / Capture | 截取指定屏幕、窗口或选区。可录制指定屏幕或选区，页面可单次勾选麦克风和系统声音。点击菜单栏“停止录屏”或再次按同一快捷键结束。 | Capture a chosen display, a window or a selection. Record a chosen display or a region with optional microphone input and system audio. Click Stop in the menu bar or repeat the same shortcut. |
| 二维码 / QR codes | 在本机把文字或网址生成二维码，复制图片或导出 PNG。框选屏幕、选图或粘贴图片可识别多个二维码。只显示文字，不自动打开链接。离页即清空。 | Create QR codes locally from text or a URL. Copy the image or export PNG. Select a screen region, choose a file or paste an image to read multiple codes as text. Links stay closed. Leaving clears the page. |
| 纯文本工具 / Plain text | 手动输入或粘贴，清除格式、去除行首尾空格、删除空行、逐行去重、合并断行或转换大小写。核对字数和预览后复制。离开时清空。 | Type or paste text. Strip formatting, trim lines, remove blank or duplicate lines, join wrapped text or change case. Review counts and preview before copying. Leaving clears the text. |
| 文本编解码 / Text codecs | 在“纯文本工具”中格式化、压缩或校验 JSON，保留数字原貌、同名键和顺序。错误标出行列。可转换 URL 组件或标准 Base64 文本。原文与结果各限 1 MiB，JSON 上限 128 层。 | Format, minify or validate JSON in Plain Text. Preserve numeric spelling, duplicate keys and key order. Errors show a line and column. Encode or decode UTF-8 text as a URL component or padded Base64. Input and output are each limited to 1 MiB. JSON nesting is capped at 128. |
| 图片转换 / Image export | 多选本机图片，批量缩小、压缩或转换格式。 | Resize, compress or convert local images in batches. |
| 图片转文字 / Text recognition | 框选屏幕、选图或粘贴图片。在本机识别中英文，支持编辑和复制。离开页面后清空。 | Select a screen region, choose a file or paste an image. Recognize, edit and copy Chinese and English text locally. Results clear when leaving the page. |
| 所有工具 / All tools | 按名称或用途搜索。只有一个结果时按回车打开。右键菜单栏图标可返回首页。 | Search by name or use. Press Return to open a single match. Right-click the menu bar icon to return home. |
| 菜单栏 / Menu bar | 点击图标调节亮度、音量和缩放。右键打开工具。可选仅在菜单栏启动。 | Click for brightness, volume and scaling. Right-click for tools. Menu-bar-only startup is optional. |
| 内建显示屏 / Built-in display | 开盖后选择已断开的内建屏，点击“重新连接”。镜像时可从这里进入排列设置。 | With the lid open, select the disconnected built-in panel and choose 重新连接 (Reconnect). Mirrored panels link to Layout. |
| 概览 / Overview | 滑块按同一宽高比缩放。双向计入尺寸取整误差，保留同组档位。下拉菜单保留全部系统模式。选定刷新率后可收藏。未确认的变更在 15 秒后还原。 | The slider accounts for rounding in both sizes to keep matching aspect ratios available in either direction. The picker lists all available modes. Star a mode and refresh rate together. Unconfirmed changes revert after 15 seconds. |
| 灵活缩放 / Flexible scaling | 按比例或手动添加尺寸。对照 HiDPI 渲染尺寸与可用模式。草稿按型号保存。 | Generate sizes by aspect ratio or specify them individually. Compare HiDPI rendering sizes with available modes. Drafts are saved by model. |
| 硬件 / Hardware | 控制苹果背光和自动亮度，查看可用的尼特和环境光读数。兼容 DDC/CI 的屏幕可调亮度、对比度、音量、静音、输入源、RGB 增益和黑电平。 | Adjust Apple backlights and automatic brightness. Inspect measured nits and ambient light where available. Compatible DDC/CI monitors expose brightness, contrast, audio, inputs, RGB gains and black levels. |
| 色彩 / Color | 调节系统夜览、定时和原彩显示。按屏调整亮度、相对色温、伽马、对比度和 RGB 增益。可用色相、饱和度和三维色表生成 ICC 色彩配置，试用 15 秒。 | Control Night Shift, schedules and True Tone. Adjust per-display dimming, warmth, gamma, contrast and RGB gains. Generate an ICC profile from hue, saturation and a 3D LUT and preview it for 15 seconds. |
| 高级 / Advanced | 按设备能力控制 HDR、旋转、参考模式和临时断开。保留最后一台实体屏。信号页区分当前时序和候选色彩格式。 | Control HDR, rotation, reference modes and temporary disconnection where supported. The last physical screen stays connected. Signal diagnostics separate current timing from candidate formats. |
| 诊断 / Diagnostics | 对照系统与显示通道的 EDID 屏幕识别数据。核对音频、位深、色度和 HDR 声明。可生成自定义 HiDPI 覆盖文件，需手动检查。 | Compare system and display channel EDID bytes. Inspect declared audio, depth, chromaticity and HDR. Generate custom HiDPI override files for manual review. |
| 排列与镜像 / Layout | 拖动吸附、设主屏、镜像和保存布局。可选唤醒或重连时试用匹配的布局。按住 ⌥ 启动可停用布局保护。 | Snap edges, choose the main screen, mirror and save layouts. Optionally preview matching layouts on wake or reconnection. Hold Option at launch to disable protection. |
| 显示器组 / Groups | 指定来源屏、跟随屏和同步项。按屏幕物理宽度匹配界面大小。 | Choose which displays drive changes, which follow and which controls sync. Match physical interface sizes across displays. |
| 虚拟显示器 / Virtual displays | 使用比例预设、自动缩放或自定模式。每台虚拟屏可设置多种分辨率和刷新率。可跟随一台或多台实体屏自动连接。 | Use aspect presets, automatic scaling or custom modes. Configure multiple resolutions and refresh rates per virtual screen. Follow any or all linked physical screens, or reconnect at launch. |
| 画中画与串流 / Picture in picture | 选择屏幕、窗口或同屏窗口组。每路可独立裁剪、逐像素映射、整数缩放、调色、旋转、翻转或加载三维色表。浮窗可置顶、锁定或穿透。 | Choose a display, a window or a group of windows on one display. Crop, map pixels 1:1, scale by integers, adjust colors, rotate, flip or apply a 3D LUT per output. Float, lock or pass clicks through a window. |
| 声音 / Audio | 切换默认输出。为各设备配置音量、静音、均衡器、声道和动态调节。 | Choose the default output and configure volume, mute, EQ, channels and dynamics for each device. |
| 局域网设备 / Network | 支持 Yamaha Extended Control v1 主区和 Philips JointSpace v1。可配对兼容的 LG webOS 和三星 Tizen 电视。 | Control Yamaha Extended Control v1 main zones and Philips JointSpace v1 TVs. Pair compatible LG webOS and Samsung Tizen TVs. |
| 快捷键与启动 / Shortcuts | 硬件和软件亮度键可跟随鼠标、焦点窗口、主屏或所有可用屏幕。保留内屏专用键。 | Target the pointer display, focused window, main display or all available displays with hardware or software brightness keys. Dedicated internal display keys remain separate. |

### 快速操作 / Quick actions

**自定菜单栏 / Customize the menu bar**

右键点图标，选择“自定菜单栏…”。在“快捷键与启动 → 菜单栏”选择图标。打开“自定左键菜单”，将十二个项目分别设为常显、展开或隐藏。下次打开时点箭头显示展开项。选屏、内屏恢复和模式确认不受影响。隐藏电量后仍可进入“所有工具”。

未显示的电量和音量控件不会请求设备读数。硬件亮度和已启用的组合亮度共用一次背光读取。两者都不显示时，菜单跳过该读取。右键的电量入口独立保留。

Right-click the icon and choose 自定菜单栏… (Customize Menu Bar). Pick a system icon and choose whether each of twelve items appears by default, on expansion or never. The next time you open the menu, use the arrow to reveal the expandable rows. Display selection, panel recovery and mode confirmation stay available. Hiding battery status leaves an All Tools button.

Hidden battery and volume controls make no device requests. Hardware and enabled combined brightness share one backlight reading. Hiding both skips it. The right-click menu keeps its own battery entry.

**文字对比度 / Text contrast**

在“图片转文字”或“二维码 → 识别”点击“框选屏幕…”。首次使用时允许屏幕录制。在同一屏幕上拖动，松开后识别。按 Esc 取消。只读取选区一帧，不保存图片，也不写剪贴板。截屏或录屏期间无法框选。

Click 框选屏幕… in Text Recognition or QR Code reading. Allow Screen Recording on first use. Drag on one screen and release to scan, or press Esc to cancel. The single frame stays in memory and leaves the clipboard untouched. Finish any active capture or recording first.

在“屏幕取色”选择本地图片。点击预览固定 9 × 9 放大网格。点击邻格可继续逐像素取色。下方最多显示五种主色。取色使用首帧 sRGB 预览，长边不超过 2048 像素，总计不超过 200 万像素。忽略全透明像素。半透明颜色显示近似原色与不透明度。移除图片或离页时释放预览。

In Color Picker, select a local image. Click the preview to anchor a 9 × 9 magnifier and select neighboring pixels. The palette offers up to five dominant colors. Sampling uses the first-frame sRGB preview, limited to 2048 pixels per side and two million pixels total. Transparent pixels are skipped. Partially transparent pixels show approximate RGB and opacity. Removing the image or leaving the page releases the preview.

在“屏幕取色”展开“文字对比度”。选择前景或背景，手填颜色、点击取色或选用最近颜色。交换两色可预览不同组合。普通和大文本的 AA、AAA 判定使用未经舍入的原始比值。仅比较不透明的 sRGB 色值。

Expand 文字对比度 (Text Contrast) in the color picker. Choose foreground or background, then type, sample or reuse a color. Swap the pair to preview both combinations. The [WCAG 2.2 check](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html) compares opaque sRGB colors and uses the unrounded ratio for AA and AAA at both text sizes.

**苹果快捷指令 / Apple Shortcuts**

打开“快捷键与启动”，点击“打开快捷指令”。新建指令，在动作搜索中输入 `MacBento`。苹果快捷指令负责组合动作和触发时间，无需在 MacBento 中另开定时器。

- 读取 Mac 铰链角度、合盖状态和电池电量。角度优先于电源标志。读数缺失时，动作返回错误。
- 获取或设置指定显示器的硬件亮度。设置范围为 0 至 100，返回实际读回的百分比。不会同步显示器组或调整软件亮度。
- 搜索“外接显示器”读取或设置音量、静音与对比度。只列出已唤醒的独立实体外屏。需要显示器支持对应的 DDC/CI 功能。音量和对比度接受 0 至 100，返回实际档位的百分比。静音开关不会反复翻转。不会切换系统音频设备或联动其他组员。
- 先在“虚拟显示器”保存配置，再搜索“获取虚拟屏连接状态”或“设置虚拟屏连接”。开关可接收上次读数。新建时核对首选模式。断开前请退出镜像，并保留一块已唤醒的独立实体屏。重复连接保留现有模式和关联规则。
- 获取或切换显示模式。先保存当前模式，再选择一块屏幕的目标尺寸和刷新率。最后把保存的模式传回“切换显示模式”即可还原。设置立即生效，核验失败时尝试恢复。没有 15 秒倒计时。
- 获取或设置 HDR 和显示器旋转角度。先保存当前开关或角度，稍后可把它传回设置动作。设置立即生效。系统不支持该功能时，动作会报告错误。
- 获取或设置软件亮度。100% 移除遮罩，0% 保留一成画面。此数值来自 MacBento 当前会话，不代表硬件背光。
- 获取或设置调色开关。关闭时暂停曲线，保留软件亮度。先在“色彩”页保存预设，再在快捷指令中搜索“应用屏幕色彩预设”。同名替换会使用新参数。改名后请重新选择。应用不改变暂停状态。后续可用“撤销屏幕色彩预设”还原上次参数。
- 设置系统夜览或原彩显示。所有写入动作均要求系统验证身份。

虚拟屏连接动作可选择离线配置。其余显示器列表只列当前可识别的独立桌面。系统标识重复或已断开时，不会改用同名显示器。已直接测试动作和打包清单，系统应用内的搜索和定时触发仍需实测。

Open 快捷键与启动 (Shortcuts and Launch) and choose 打开快捷指令 (Open Shortcuts). Create a shortcut and search for `MacBento` in the action library. Shortcuts controls order and timing, so MacBento needs no additional timer.

- Read hinge angle, lid state or battery percentage. The angle takes priority over the power flag. Missing data returns an error.
- Get or set hardware brightness on one display. The setter accepts 0 to 100 and returns the verified percentage. Software dimming and group sync stay unchanged.
- Search for 外接显示器 to read or set volume, mute or contrast. Only awake, independent physical monitors appear. Each monitor needs DDC/CI support for that control. Volume and contrast accept 0 to 100 and return the actual hardware percentage. Mute sets an explicit state. The system audio device and group members remain unchanged.
- Save a profile in Virtual Displays, then search for 获取虚拟屏连接状态 (Get Virtual Display Connection) or 设置虚拟屏连接 (Set Virtual Display Connection). Pass the saved status back to the setter to restore it. New connections verify the preferred mode. Stop mirroring and keep an independent physical display awake before disconnecting. Repeated connections preserve the current mode and linking rules.
- Get or switch a display mode. Save the current mode, select a screen size and refresh rate, then pass the saved mode back to Switch Display Mode to restore it. Changes take effect immediately without a 15-second countdown. Failed verification triggers a restoration attempt.
- Get or set HDR and display rotation. Save the current switch value or angle and pass it back to the setter later. Changes take effect immediately. Unsupported controls return an error.
- Get or set software brightness. At 100% the overlay is removed. At 0% a tenth of the image remains visible. This is the MacBento session value, independent of the backlight.
- Read or change whether color adjustments are enabled. Pausing the curves preserves software brightness. Save a preset in Color, then search for 应用屏幕色彩预设 in Shortcuts. Replacing the same name updates its settings. Reselect after renaming. Applying preserves suspension. Use 撤销屏幕色彩预设 to restore the prior settings.
- Set Night Shift or True Tone. All write actions require system authentication.

Connection actions include saved offline virtual displays. Other display lists include only uniquely identified current desktops. A disconnected or ambiguous display never falls back to one with the same name. Tests cover direct action invocation and bundle metadata. Discovery and scheduled execution inside Shortcuts remain unverified.

在“所有工具”搜“窗口微调”“截图裁剪”或“进程趋势”可定位功能页。搜索“屏幕识别”可找到文字和二维码。搜索“色板”进入图片取色。搜索“电视电源”或“传输色彩”会列出外接屏。搜索“放大率”找显示器。搜索“坏点”找屏幕检测。搜索“系统声音”或“录屏画质”找录屏。搜“对比度 自动化”找快捷指令。搜索“截图标注”“画中画 暂停”“匹配实体屏”“电池趋势”可直达对应页面。“画面保护”“拖动分屏”“进程详情”和“单位换算”分别指向对应页面。搜“时间戳”找快速启动。搜“分项同步”找显示器组。搜“指针定位”或“画中画方案”找画中画。搜“虚拟屏复制”或“父子进程”找到复制和跳转入口。输入“HDR 快捷指令”或“虚拟屏 快捷指令”可找到自动化入口。搜“渲染位深”“同步变化量”“自定边角”或“JSON”可打开对应页面。搜索“参照屏对齐”“常用颜色”“文字标注”或“分辨率收藏”可找到新入口。搜索本身不会申请权限或检测硬件。

In All Tools, try “nudge window”, “crop screenshot” or “process trends”. Search 屏幕识别 for text and QR scanning, 色板 for the image palette, 电视电源 for external displays or HDR 快捷指令 for automation. Use 传输色彩 for external signal formats, 放大率 for display magnification or 系统声音 for recording with system audio. Search dead pixel for monitor tests, recording fps for quality limits or monitor volume shortcuts for automation. Search 画面保护, 拖动分屏, 进程详情 or 单位换算 for picture protection, drag tiling, process details or unit conversion. Search for screenshot markup, pause pip, virtual aspect ratio or battery trend to jump to each tool. Try unix timestamp, sync receivers, pip cursor or virtual shortcuts to find time conversion, group settings, picture in picture or Shortcuts. Search for pip setup, duplicate virtual display or parent process to reopen a picture, copy a display or inspect a process. Try bit depth, delta sync, snap areas or JSON to find the corresponding tools. Search for align displays, swatches, text labels or mode slots. Searching requests no permissions and performs no hardware probes.

**时间戳换算 / Timestamp conversion**

在“所有工具”或“快速启动”中输入 `时间 1704067200123` 或 `时间 2024-01-01 08:00:00`。结果列出本地时间、UTC、Unix 秒和毫秒。每行可复制。回车默认把时间戳转本地时间，把日期转整数秒，有小数时转毫秒。缺少时区时按本地时间解析。遇到夏令时重复时刻，请指定偏移量，例如 `+08:00`。普通数字和日期仍用于搜索。

In All Tools or Quick Launch, type `time 1704067200123` or `time 2024-01-01T08:00:00.123+08:00`. Copy local time, UTC, Unix seconds or milliseconds. Return converts a timestamp to local time and a date to whole seconds or milliseconds if needed. Dates default to local time. Supply a UTC offset to disambiguate repeated times. Bare numbers and dates remain searches.

**搜索框计算与换算 / Calculator and unit conversion**

在“所有工具”或“快速启动”中输入 `27 英寸转厘米`、`72°F to °C`、`1 GiB in MB` 或 `2560px / 2`。按回车复制结果和单位。支持长度、面积、重量、温度、容量和数据大小。区分位与字节。像素仅做乘除，不猜测实际尺寸。

Enter a conversion in All Tools or Quick Launch, such as `27 in to cm`, `72°F to °C`, `1 GiB in MB` or `2560px / 2`. Press Return to copy the value and unit. Length, area, mass, temperature, volume and data size are supported. Bits and bytes are distinct. Pixels support multiplication and division without assuming a physical size.

在首页或“快速启动”中输入 `(12.5 + 3.5) × 4` 或 `200 × 15%`。按回车或点击“复制结果”复制纯文本。百分号把紧邻的数值除以 100。类似日期的输入保留搜索功能，加前导等号可强制计算。支持全角符号、256 个 Unicode 标量、16 层括号和最多 38 位的十进制数。计算在本机完成，不保留历史。

Type `(12.5 + 3.5) × 4` or `200 × 15%` on the home page or in the launcher. Press Return or click 复制结果 to copy plain text. A percent sign divides the preceding value by 100. Date-like text stays in search unless prefixed with `=`. Input accepts full-width symbols, up to 256 Unicode scalars, 16 nested parentheses and 38 digits per number. Calculations run locally without a history.

**哪些应用在请求防休眠 / Inspect sleep requests**

在“电池状态”点“哪些应用在请求防休眠？”旁的“查看”。按进程列出保持亮屏、阻止空闲休眠、阻止系统睡眠和网络保活请求。点“刷新”才重新读取。收起或离页时清空列表。名称缺失时只显示进程编号。不记录窗口标题、路径或请求说明。

系统会根据供电、网络和温度决定是否采纳请求。这份列表不能判断合盖后电脑会不会睡眠。查看列表不会改动合盖选项或阻止睡眠。

In Battery, click 查看 beside the sleep requests question. The list groups display, idle, system and network requests by process. Refresh reads a new snapshot. Collapsing the list or leaving the page clears it. Missing process names show only the process ID. Window titles, paths and reason strings are excluded.

Power, network and temperature conditions affect which requests macOS honors. The list cannot predict sleep on lid closure. Viewing it leaves lid preferences and sleep behavior unchanged.

**防休眠 / Prevent idle sleep**

默认关闭。右键点菜单栏图标，选“临时防休眠”。可选“仅 Mac”或“Mac 和显示器”。可设为 15 分钟、30 分钟、1 小时、2 小时、4 小时或直到退出。运行时图标变成咖啡杯。防休眠快捷键可以开始一小时亮屏，也可以结束当前临时请求。

在“电池状态”可开启每次运行时防休眠。在显示器的“高级 → 睡眠”可设为连接这台屏幕时防休眠。两项单独保存。按屏规则要求设备身份唯一。全局或按屏规则生效时会请求保持所有屏幕唤醒。临时计时独立结束。要关闭所有请求并删除离线屏幕的规则，点“清除全部…”。

使用[系统电源请求](https://developer.apple.com/documentation/iokit/iopmlib_h/iopmassertiontypes)。只阻止空闲休眠。主动睡眠和模拟合盖独立生效。系统在低电量或过热时仍可进入睡眠。

Off by default. Right-click the menu bar icon and choose 临时防休眠 (Keep Awake). Choose the Mac alone or the Mac and displays for 15 minutes, 30 minutes, 1, 2 or 4 hours, or until quit. A coffee cup indicates an active request. A configurable shortcut starts a one-hour display session or ends the current temporary session.

Battery Status can enable prevention at every launch. Under a display’s Advanced → Sleep section, enable it while that display is connected. These rules persist separately. A display rule requires a unique online identity. Either rule keeps all screens awake even when a temporary session ends. Clear All ends every request and removes rules for disconnected displays, too.

The app requests idle sleep prevention through IOKit. Manual sleep and simulated lid closure remain independent. Low battery or thermal conditions can still put the system to sleep.

**电量提醒 / Battery alerts**

在“电池状态”分别启用低电量提醒和充到目标提醒。两项默认关闭。使用电池时降至 20% 或接通电源时充到 80% 可收到本地通知。低点可设为 1–50%，高点可设为 51–100%。提醒不改变充电行为。

首次启用时按需请求通知权限。启动、启用和调整阈值后先记录当前电量，跨过阈值才提醒。同向波动至少离开两个百分点才能再次提醒。App 退出后提醒停止。

In Battery Status, low and target charge alerts start off. Enable each separately to receive local notifications at 20% on battery or 80% on external power. Set the low threshold from 1–50% and the high threshold from 51–100%. Alerts leave charging behavior unchanged.

Enabling alerts can request notification permission. The first reading after launch, activation or threshold changes establishes a baseline. An alert requires a crossing. While the power source stays the same, move at least two percentage points away to rearm. Alerts stop when the app quits.

**电池容量与功率 / Battery capacity and power**

“电池状态”在窗口变为可见和手动刷新时读取剩余、满充与设计容量。满充与设计容量的比值独立于系统报告的健康状况。电池端功率按电压与电流估算。电流与供电状态冲突时不估算。适配器标称功率单独显示。展开“电池趋势”后每 10 秒记录电量和电池端估算功率。正值为充电，负值为放电，缺测处留空。只在内存保留最近 10 分钟，收起、离页或隐藏窗口即清空。

Battery reads remaining, full and design capacity when the panel becomes visible or you refresh it manually. The full-to-design capacity ratio is separate from system health. Battery power is estimated from voltage and current only when the current agrees with the power state. The adapter rating appears separately. Expand 电池趋势 (Battery trends) to sample charge level and estimated battery power every 10 seconds. Positive values indicate charging, negative values indicate discharge and gaps indicate missing readings. Up to 10 minutes stay in memory. Collapsing the section, leaving the page or hiding the window clears the history.

**按需启动与活动监控 / On-demand launch and Activity**

在“快捷键与启动”启用“启动时只显示菜单栏图标”。启用模式保护、布局保护、自动连接虚拟屏、顶排媒体键或全局快捷键时，应用在启动时加载桌面和窗口菜单。只启用模拟合盖时，应用先独立运行合盖控制器。首次打开工具时才加载显示模式和窗口菜单，保留已有的合盖状态与待恢复屏幕。只保留手动连接的虚拟屏，或删除最后一个快捷键，都不会触发后台启动。

Enable menu-bar-only launch under Shortcuts. Mode protection, layout protection, automatic virtual display connections, native media keys and global shortcuts load the workspace at startup. If only simulated lid closure is enabled, its controller runs independently. Opening tools loads display modes and window menus while keeping the same controller and pending restorations. Manual-only virtual displays and empty shortcut lists do not trigger background startup.

点击进程行可查看运行时长、线程总数、运行中线程、父进程和最多 16 个子进程。只使用核对过的短名称，不读路径或命令参数。进程退出、编号复用或权限受限时不沿用旧详情。点按已核验的父进程或子进程名称即可跳转。按 Esc 逐层返回。暂停时仅展示已有读数。返回列表保留搜索和排序。打开详情才记录当前进程的 CPU、记账内存和磁盘读写速率。每项曲线按最近 30 次采样的峰值缩放。缺测处留空。暂停时冻结，换进程或隐藏详情即清空。

打开“活动监控”才创建采样器。默认每 5 秒更新，可改为 2 或 10 秒。暂停时仅保留画面。切页、最小化、窗口完全被遮住或关闭时，取消采样并清空快照。只保留上一轮差分计数、一份进程列表和每条趋势最近的 30 个点。每行记录占 64 字节，另计名称等动态数据。可读进程数低于计数表容量一半时，按实际数量重建。不会写入磁盘或结束其他进程。

整机 CPU 按全部核心计算。进程 CPU 以一个满载核心为 100%。整机内存用匿名页减可回收页，再加有线页与压缩器实际占用页估算。进程列显示系统记账内存。磁盘总览显示启动数据卷可用容量。进程表复用同一次系统查询，按实际间隔计算每秒读写字节数。该读数汇总所有卷。网速汇总运行中的 `en` 数字接口。首轮和缺失读数显示为横线。

Select a process for uptime, total and running threads, the parent and up to 16 children. Only verified short names appear. Paths and arguments stay private. Old details are discarded on exit, PID reuse or failed access. Click a verified parent or child name to inspect it. Press Esc to step back. While paused, navigation uses only the frozen sample. Returning to the list keeps the filter and sort order. Opening details starts a history of CPU, physical footprint and disk read and write rates for that process. Each chart scales to its own peak over the last 30 samples. Missing rates leave gaps. Pausing freezes the charts. Switching processes or hiding details clears them.

Opening Activity creates the sampler. It refreshes every 5 seconds by default, with 2 and 10 seconds available. Pause retains the visible values. Switching pages, minimizing, fully covering or closing the window cancels sampling and clears the snapshot. Only the previous counters, one process list and 30 points per trend are kept in memory. Each row occupies 64 bytes plus dynamic storage such as names. The counter table shrinks when readable processes fall below half its capacity. The monitor saves no logs and cannot terminate processes.

System CPU spans all cores. A process using one full core reads 100%. System memory estimates non-purgeable anonymous pages plus wired and compressed physical pages. The process column shows physical footprint. Disk space refers to the startup data volume. The same per-process query supplies disk counters across volumes. Rates use the time between samples. Network rates sum active numbered `en` interfaces. Dashes indicate missing or initial rate data.

![示例进程按磁盘读出速率排序 / Sample processes sorted by disk read rate](Packaging/DiskRates.png)

**图片转换 / Image export**

在“常用工具 → 图片转换”多选本地 PNG、JPEG、TIFF 或 HEIC。每份文件只接受一张静态图片，上限 64 MiB 和 3600 万像素。可设置最长边，保留原比例，只缩小。PNG 保留透明度。JPEG 和 HEIC 可调质量，透明部分合成白色。只显示系统可编码的格式。

确认输出目录后逐张导出。统一为 8 位 sRGB，广色域和 HDR 会有变化。输出不复制定位和拍摄信息。重名自动加序号，保留原文件。取消或离页时保留已完成的副本。进度页只比较成功文件的前后大小。压缩结果也会因内容和格式而变大。

Choose 图片转换 (Image Export) under Utilities. Select local PNG, JPEG, TIFF or HEIC files. Each file must hold one still image up to 64 MiB and 36 megapixels. Set an optional maximum edge to scale down proportionally. PNG keeps transparency. JPEG and HEIC offer adjustable quality and flatten transparency onto white. Available encoders depend on the system.

After you confirm the destination, the app exports one image at a time in 8-bit sRGB. Wide-gamut and HDR content can change. Copies omit source location and camera metadata. Name conflicts receive a numeric suffix. Cancelling or leaving the page keeps completed copies and preserves originals. Size totals cover successful exports. Some conversions increase file size.

**置顶图片 / Pin images**

打开“截屏与录屏”或右键图标进入同名菜单。选择本地 PNG、JPEG、TIFF 或 HEIC，或置顶 MacBento 最近保存到文件的截图。可同时置顶三张，分别调整大小、位置和透明度。浮窗也会出现在后续截屏和录屏中。

图片上限为 64 MiB 和 3600 万像素。预览长边最多 2048 像素，总计最多 200 万像素。复制按钮只复制预览。关闭后释放该预览。退出后不恢复浮窗。

Open Capture from the control window or the right-click menu. Choose a local PNG, JPEG, TIFF or HEIC file, or pin the last screenshot saved to a file by MacBento. Resize, move and adjust the opacity of up to three floating images. Visible pins can appear in subsequent captures and recordings.

Files are limited to 64 MiB and 36 megapixels. Each preview is capped at 2048 pixels on its longest edge and two megapixels in total. Copy places the preview on the clipboard. Closing releases the preview. Pins do not reopen after relaunch.

**截屏和录屏 / Screenshots and recordings**

在“截屏与录屏”中选择“整屏目标”。默认主屏。镜像组共用一个画面。此选择只用于本页的整屏截图和录屏，不存入偏好。菜单和快捷键仍使用主屏。窗口和选区不受影响。

启动前复核屏幕身份、位置、尺寸、主屏和镜像状态。发现目标变化即中断，请重新选择。系统发出变化通知需要时间，录屏时请避免拔线或改变排列。

Select 整屏目标 in Capture to choose the display for full-screen screenshots and recordings. The main display is initially selected. Mirrored displays share one image. This choice stays in the panel. Menus and shortcuts keep using the main display. Window and region capture stay independent.

Before launch, MacBento rechecks identity, position, dimensions, primary status and mirroring. If it detects a target change, it interrupts capture. Select the display again. Avoid disconnecting or rearranging displays during recording because system notifications can arrive late.

“截屏时暂时隐藏软件调光遮罩”默认关闭。开启后，MacBento 直接截取整屏、选区或窗口时，已调暗的屏幕会在倒计时结束后暂时变亮。截屏结束、失败或取消后，按最新亮度恢复。录屏和系统工具栏不受此开关影响。

Hide software dimming overlays during screenshots is off by default. For direct MacBento screenshots of a display, an area or a window, dimmed screens temporarily brighten after the countdown. The latest dimming levels return on completion, failure or cancellation. Recordings and the system Screenshot toolbar are unaffected.

打开页面不会开始采集。可选 3、5 或 10 秒倒计时。截图可直接拷贝到剪贴板，或以 PNG、JPEG、TIFF 存到“图片/MacBento”。默认保存 PNG。整屏截屏可带指针，窗口截屏可去掉阴影。这些设置也适用于快捷键。

视频保存到“影片/MacBento”。在同一屏幕上拖动，松开确认选区，按 Esc 取消。录屏默认手动停止。可选 5 秒至 60 分钟后自动停止，时长从录制开始计算。更多选项请用[系统截屏工具栏](https://support.apple.com/en-us/102618)。系统可要求屏幕录制权限。

Capture starts only on request. Optional delays are 3, 5 or 10 seconds. Copy screenshots to the clipboard or save PNG (default), JPEG or TIFF files in `~/Pictures/MacBento`. Include the pointer in full-screen shots or remove the shadow from window shots. Shortcuts use the same preferences.

MOV recordings go to `~/Movies/MacBento`. Drag on a single screen and release to confirm a recording area. Press Esc to cancel selection. Stop manually by default or pick a duration between 5 seconds and 60 minutes. The countdown is separate from the recording time. For more options, use the [system capture toolbar](https://support.apple.com/en-us/102618). macOS may request Screen Recording access.

打开快速启动时才扫描本机应用目录。仅收藏标识会保存。图片识别只在本机运行。只有点击粘贴或复制才会读写剪贴板。电池页与电量提醒共用系统电源事件。最小化、完全遮挡窗口或离开页面时清空详情和防休眠请求列表。未启用提醒时同时停止监听。

The launcher scans application directories only when opened or refreshed. Only favorite identifiers persist. Image recognition runs on the Mac. The text tool accesses the clipboard only on explicit paste or copy. The battery panel and alerts share a power event subscription. Minimizing, fully covering the window or leaving the page clears details and sleep requests. It releases the subscription when both alerts are off.

在 macOS 15 及以上，可勾选“仅本次录入系统声音”，也可另选麦克风。整屏或框选都使用[系统录屏接口](https://developer.apple.com/videos/play/wwdc2024/10088/?time=521)。选区只限制画面。其他应用和通知的声音都会进入录制范围。每次录制都要重新勾选。录制时菜单栏标明音源。退出时等待系统封装文件。最终能读到音轨不代表两种音源都录到了声音。

macOS 15 起可为本次录制选择帧率上限（15、24、30、60 帧每秒）和画面上限（720p、1080p、1440p、2160p）。横竖屏与选区都按比例缩小，不放大。自定画质或录入系统声音时使用 MOV，未指定帧率时上限为 30 帧每秒。实际帧率受屏幕内容和硬件限制。画质选择不会打开音源。菜单和快捷键沿用默认画质。画布每边最多 4096 像素，合计不超过 1000 万像素。超过时按比例缩小。构建此功能需 Xcode 16 及以上和对应 SDK。macOS 14 保留无声和仅麦克风录制。

On macOS 15 or later, select 仅本次录入系统声音 (Include system audio once) and optionally enable the microphone. Full-screen and region recordings use [ScreenCaptureKit](https://developer.apple.com/videos/play/wwdc2024/10088/?time=521). A selection limits video only. Audio can include other apps and notifications. Both choices reset after use. The menu bar shows active sources. Quitting waits for file finalization. A detected track cannot confirm that both sources are audible.

On macOS 15 or later choose a frame rate cap of 15, 24, 30 or 60 fps and a size limit of 720p, 1080p, 1440p or 2160p for one recording. Portrait, landscape and region recordings scale down proportionally without upscaling. Custom quality or system audio uses MOV and defaults to a 30 fps cap. Actual rates depend on the scene and hardware. Quality choices leave audio off unless explicitly enabled. Menu and hotkey recordings retain default quality. Larger frames are scaled down to fit 4096 pixels per side and 10 million total pixels. Building this feature requires Xcode 16 or later and its SDK. Silent and microphone-only recording remain available on macOS 14.

“显示鼠标点击”可以记住选择。录屏默认无声。要录入默认输入，请在录屏页面勾选“仅本次录入麦克风”并点击开始。系统在需要时请求权限。离页、启动或取消后须重新勾选。菜单和快捷键不会启用麦克风。系统工具栏有独立设置。录制结束后检查影片是否包含音轨。缺轨或无法读取时保留文件并提示。音轨存在无法证明录到了人声。

Show Mouse Clicks persists across recordings. Video is silent by default. To include the default input once, check 仅本次录入麦克风 in the recording panel and start there. macOS requests permission if needed. Leaving, starting or cancelling clears the choice. Menu commands and keyboard shortcuts remain silent. The system toolbar has independent settings. MacBento checks for an audio track and keeps the file with a warning if the track is missing or unreadable. A track alone cannot confirm audible speech.

**截图标注 / Screenshot markup**

在“截屏与录屏”标注最近截图，或选择本机单张 PNG、JPEG、TIFF、HEIC。拖动绘制箭头、方框或实心遮盖。选“文字”输入最多 80 字的单行标签，或选“序号”自动编号。点按或拖动放置，可选字号和底色。撤销和重做时同步更新序号。文件上限为 64 MiB 和 3600 万像素。预览最多 200 万像素。选“裁剪”拖出保留范围，松手生效。多次裁剪和标注共用撤销与重做。复制或另存时按选区的原始分辨率合成为 8 位 sRGB PNG，不覆盖原图。关闭即清空笔画。

In Capture, annotate the last screenshot or select a local single-frame PNG, JPEG, TIFF or HEIC up to 64 MiB and 36 megapixels. Drag to draw arrows, rectangles or opaque covers. Type a single-line label of up to 80 characters or choose automatic step numbers. Click or drag to place labels. Pick a size and background color. Undo and redo keep the step sequence in sync. Previews use up to 2 megapixels. Choose 裁剪 (Crop), drag over the area to keep and release to apply. Crops and annotations share undo and redo. Copy or save the selected pixels as an 8-bit sRGB PNG at the original resolution. The original stays intact. Closing the editor discards the marks.

**单屏色彩预设 / Per-display color presets**

在显示器的“色彩”页输入名称，点“保存当前参数”。每屏最多 32 条。保存软件调光、色温、对比度、三色增益和整体及分通道曲线。可以改名。同名替换和删除需要确认。启动时不自动套用。

点“应用”只改变当前屏幕。可撤销上次应用。手动修改参数、切换暂停状态或更换 ICC 后撤销点失效。应用预设保留调色暂停状态，不改硬件背光、ICC 或其他屏幕。要求这块屏幕处于唤醒状态、有独立桌面、身份唯一，且没有正在试用的色彩配置。

Under Color, name the current settings and click 保存当前参数. Save up to 32 presets per display with software dimming, temperature, contrast, RGB gains and overall and per-channel curves. Rename entries or confirm replacement and deletion. Nothing applies automatically at launch.

Apply affects only this screen. Undo restores the previous settings until you change an adjustment, toggle suspension or switch ICC profiles. Presets preserve suspension and leave hardware brightness, ICC and other displays alone. The target must be awake, uniquely identified and on an independent desktop without a profile trial in progress.

**快速试用色彩收藏 / Quick color profile previews**

在显示器的“色彩”页收藏最多五个已安装的色彩配置文件（ICC）。左键菜单可试用所选屏幕的收藏。“快捷键与启动”可绑定五个槽位，也可设置上一个和下一个。按键以指针所在屏幕为准，循环时跳过失效与重复文件。打开菜单时只读收藏，选择后才枚举系统配置。

切换会重置当前调色参数。独立窗口给出 15 秒确认时间。到期未确认时只恢复原来的色彩配置。其他应用在试用期间另选的配置会保留。

Save up to five installed ICC profiles per display under Color. Preview them on the selected screen in the left-click menu. Bind individual slots or cycle backward and forward in Shortcuts and Launch. Keyboard commands target the screen under the pointer. Cycling skips missing and duplicate files. The menu reads saved slots and waits until selection to enumerate installed profiles.

Switching resets current tone adjustments. A separate window gives you 15 seconds to confirm. A timeout restores only the previous color profile. A different profile selected in another app during preview is preserved.

**明暗曲线 / Tone curves**

在显示器的“色彩”页选择“全部”、红、绿或蓝。各通道的伽马与整体伽马相乘。高光、阴影分别叠加，限制在 ±100%。每次都从原始曲线开始计算。分组时只同步当前调节的参数。暂停调色保留参数和软件亮度。此处采用独立算法，未校准到其他软件的同名数值。

In Color, choose all channels or red, green or blue. Channel gamma multiplies the overall gamma. Highlights and shadows add separately with a ±100% limit. Each change starts from the original curves. Groups sync only the edited parameter. Suspending color adjustments keeps the settings and software brightness. The curves use an independent algorithm and are not calibrated to other apps' slider values.

**屏幕检测 / Monitor test**

在显示器的“诊断 → 屏幕检测”中选择纯色、中灰、16 级灰阶、渐变或网格。点“全屏检测”后用左右键切图。按 Esc、点按或切走即可退出。请目测坏点、色带和变形。工具不自动判断面板缺陷，也不更改屏幕设置。[检测项目参考](https://www.eizo.eu/monitor-test/)

In Diagnostics → Monitor Test, select a solid color, gray, 16 steps, a gradient or a grid. Start full screen and use the arrow keys to step through patterns. Press Esc, click or switch away to exit. Inspect pixels, banding and geometry visually. The tool leaves display settings untouched. [Pattern reference](https://www.eizo.eu/monitor-test/)

**HDR 余量 / HDR headroom**

在“高级”查看屏幕的理论最大余量。超过 1 倍时，可点击“检测 3 秒”。屏幕左下角会短暂显示 2 × 2 像素的亮点。每 125 毫秒读取系统余量，结束后显示本次峰值。取消、离开、失焦或切换模式会终止检测。

1 倍代表标准白色。系统报告的倍数无法直接换算成实测尼特。检测不读取桌面、不改变背光设置。只读查询 `--cli read main edrHeadroom potentialEDRHeadroom` 不显示亮点。

In Advanced, check the panel’s potential headroom. Above 1×, click 检测 3 秒 (Test for 3 seconds). A 2 × 2 pixel highlight appears near the lower left. MacBento samples system headroom every 125 ms and shows the peak. Canceling, leaving the page, losing focus or changing modes ends the test.

The reference at 1× is SDR white. This ratio alone cannot determine luminance in nits. The test leaves backlight settings untouched and reads no desktop content. The passive query `--cli read main edrHeadroom potentialEDRHeadroom` draws no highlight.

**外屏传输色彩 / External display signal format**

在“高级 → 传输色彩”查当前连接的格式。试用需 Apple 芯片、macOS 27、独立直连外屏和可用的非公开接口。当前格式必须可还原。可选项取系统列表和驱动候选的交集，保持当前传输曲线。切换前请核对编码、位深与电平范围。

确认试用后，显示器会短暂重连，存在黑屏风险。连续两次读回一致后才可保留。15 秒未确认则尝试还原。屏幕或格式被其他程序更改时停止覆盖。更改仅在本次运行中生效。外屏实际写入和恢复尚未实测。[格式说明](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/color-mode/)

Under Advanced → 传输色彩, inspect the active connection format. Trials require Apple silicon, macOS 27, a directly connected independent monitor and working private interfaces. The original format must be available for rollback. Choices preserve the transfer function and require agreement between the system and driver. Check encoding, bit depth and signal range before starting.

A trial may briefly interrupt video or leave the display blank. Keeping a change requires two matching readings. Without confirmation, the app attempts rollback after 15 seconds. A conflicting change stops further writes. The configuration is limited to this session. Switching and recovery on an external monitor remain unverified. [Format guide](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/color-mode/)

**内建 XDR 亮度试用 / Built-in XDR brightness trial**

![模拟界面，未连接 XDR 测试屏 / Sample interface without a physical XDR test panel](Packaging/XDRTrial.png)

在已识别的 Apple 芯片内建 XDR 屏上，打开“高级”，选择 1.05 至 1.50 倍并确认试用。需要开盖、独立桌面、原厂色彩配置、默认调色和 100% 软件亮度。低电量警告、低电量模式或温度过高时停用。

试用最多 15 秒，含最多 5 秒预热。连续两次满足余量后才尝试放大整屏色表。离页、切换应用或结束时会核对原屏与当前色表，再尝试恢复。此功能不改变硬件背光，不保存增益。

扩展值超出[苹果公开的色表范围](https://developer.apple.com/documentation/coregraphics/cgsetdisplaytransferbytable(_:_:_:_:_:))。存在偏色、高光丢失和黑屏风险。色表读回不能证明实际亮度。仅用合成曲线验证，尚未实测 XDR 面板。若提示还原失败，请在系统设置中检查显示器颜色。

On a recognized Apple silicon laptop with a built-in XDR panel, open Advanced and confirm a gain of 1.05× to 1.50×. The lid must be open. Use an independent desktop, the factory profile, default color adjustments and 100% software brightness. The trial stops on low battery warnings, Low Power Mode or high thermal load.

The 15-second limit includes up to five seconds of warm-up. Two consecutive headroom readings must support the requested gain before the app tries a display-wide transfer table. Leaving the page, switching apps or ending the trial triggers identity and table checks before restoration. The gain is temporary and leaves hardware backlight settings untouched.

Extended values exceed Apple’s documented range. Risks include color shifts, clipped highlights and a black screen. Table readback cannot verify luminance. Tests used synthetic curves only. Physical XDR behavior remains unverified. If restoration fails, check display color in System Settings.

**HDMI 电视遥控（实验功能）/ HDMI TV remote (experimental)**

Apple 芯片原生版支持手动检测 [HDMI-CEC](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/hdmi-cec-and-displaylink/) 通道。请先在电视上开启 HDMI-CEC。兼容性取决于 Mac、连接方式和电视。[Apple 列出的转接器](https://support.apple.com/en-us/108928)需要 macOS 14.4 或以上。只保留一台外接设备，断开多余的虚拟屏。进入这台屏幕的“硬件”，点“检测连接”。检测只读现有通道，不改变系统分配的播放地址。

通道已启用且地址唯一时，可发送音量加减、静音切换和 HDMI 1–15 输入选择。显示的端口编号是指令范围，不代表检测到的输入数量。切换前需要确认。切到其他输入会使 Mac 画面消失。发送反馈只表示通道返回的结果，实际状态请在电视上核对。尚未在真实电视上验证。

直连电视还可手动请求待机或唤醒。两项整机睡眠与唤醒联动分别授权，默认关闭。仅屏幕熄灭时不联动。MacBento 须保持运行。唤醒时须能重新识别同一台电视及其通道。通道消失时不重试。可在“电池状态”停止联动，电视离线时也有效。若系统已控制电视电源，请保持联动关闭。

On Apple silicon, enable HDMI-CEC on the TV first. Compatibility depends on the Mac, adapter and TV. [Apple’s listed adapters](https://support.apple.com/en-us/108928) require macOS 14.4 or newer. Connect only one external display and disconnect extra virtual displays. In Hardware, choose 检测连接 (Detect Connection). Detection reads the existing channel and playback address without changing either.

An enabled channel with a unique address supports volume up, volume down, mute toggle and HDMI 1–15 requests. The numbers represent available commands, not a detected port count. Confirm before switching. The Mac picture disappears when the TV selects another input. Transmission status describes the channel response. Verify the result on your TV. Physical TV operation remains untested.

For one directly connected TV, request standby or wake manually. Following Mac sleep and wake requires separate opt-ins. Both default to off. Display sleep alone does not trigger either. Keep MacBento running. Wake requires the same TV and channel to be available again. There are no retries. Remove a rule from Battery even while the TV is offline. Leave both options off if macOS already controls TV power.

**自定外接屏输入源 / Customize monitor inputs**

打开外接屏的“硬件”。支持 DDC 输入源读取时，进入“输入源 → 编辑列表”。可从设备声明导入，或填写 1 至 255 的十进制编号，也接受带 `0x` 前缀的十六进制。可指定名称、图标、组内顺序和四个分组，也可单独隐藏。每台显示器独立保存。停用列表会保留编辑内容。

启用自定列表后，左键菜单显示该屏幕的可见输入源。仅打开菜单时不查询硬件输入源。

保存不会发送切换命令。切换前请核对屏幕与编号。切换后 Mac 画面会从该输入消失，部分设备需要用实体按键切回。硬件使用标准的 DDC 输入源控制码 `0x60`。脚本切换使用十进制编号。

Under Hardware on an external monitor that reports DDC input selection, open Input Source → Edit List. Import reported inputs or enter codes from 1 to 255 in decimal or `0x` hexadecimal. Choose a name, icon, order and one of four groups, or hide an input. Disabling a custom list keeps the edits for that display.

Enabled custom lists also appear in the left-click menu. The menu uses saved entries without querying hardware inputs.

Saving a list sends no switch command. Verify the display and input before confirming. Switching away removes the Mac picture on that input. Some monitors require physical controls to switch back. Hardware writes use standard DDC code `0x60`. Command-line input codes are decimal.

**显示器组分项同步 / Per-control display sync**

选“显示器组”并编辑一个组。在“同步项目”中为硬件亮度、软件亮度、对比度、显示器音量或调色勾选“自定名单”。逐行选择“来源”和“接收”。例如，主屏亮度可同步到两块副屏，音量只同步到其中一块。勾选“仅允许主屏发起同步”后，来源还须是主屏。没有有效配对时，该项暂停。未自定的项目沿用组默认来源。

“同步变化量”可分别用于软件亮度、硬件亮度、对比度和显示器音量。来源从 40% 调至 50% 时，接收屏从 60% 调至 70%，到达量程边界后停止。默认仍同步到相同值。同一接收屏同时命中两种规则时，同值优先。硬件变化量以实际读回为准。

自定名单不会自动加入新成员。保存不改变当前读数。用本应用的单屏控件调节时，重叠组的同一接收屏只更新一次。没有新增后台轮询。[同步设置参考](https://betterdisplay.pro/guide/interface-reference/settings/groups/group/synchronization/)

In Display Groups, edit a group and enable 自定名单 (Custom list) for hardware brightness, software brightness, contrast, display volume or color. Choose sources and receivers per control. For example, share main display brightness with both secondary screens and volume with only one. Optionally require the source to be the main display. A control pauses without a valid pair. Other controls keep the group defaults.

Enable 同步变化量 (Sync changes) independently for software brightness, hardware brightness, contrast or display volume. A 40% to 50% change moves a receiver from 60% to 70%, within its own limits. Matching absolute values remains the default and takes priority for overlapping receivers. Hardware deltas use actual readback.

New members stay outside custom lists until selected. Saving leaves current settings unchanged. When using a single-display control in MacBento, shared receivers update only once across overlapping groups. No background polling is added. [Sync settings reference](https://betterdisplay.pro/guide/interface-reference/settings/groups/group/synchronization/)

**组合亮度 / Combined brightness**

选择显示器，打开“概览”。设备提供背光读数时，可开启“组合亮度”。默认关闭。概览和菜单栏共用这块屏幕的配置。单独调节硬件或软件亮度后，若两个读数无法对应同一位置，组合滑块显示“手动”。移动该滑块即可同步两路亮度。

高于切换点时调节硬件背光。低于切换点时把背光保持在下限，用软件继续调暗。Apple 屏幕的初始切换点为 25%，其他屏幕为 50%。展开“调节范围”可自定切换点和背光下限。初始下限为 10%。设为零时部分屏幕会熄灭。

开关和范围设置本身不改变画面。拖动组合滑块只调节选中的屏幕，不同步到组员。应用先核对背光读数，再应用软件调光。退出时软件调光会撤回，硬件亮度保持不变。此功能不提供 XDR 超亮。

Select a display and open Overview. When the hardware reports brightness, you can enable Combined Brightness. It starts off. Overview and the menu bar share the setting per display. If the two levels cannot map to one position after separate adjustments, the combined slider shows Manual. Move it to synchronize both levels.

Above the crossover, the slider controls the backlight. Below it, the backlight stays at its floor and software dimming takes over. The initial crossover is 25% on Apple displays and 50% on others. Expand the range controls to change the crossover and the hardware floor. The floor starts at 10%. Some panels turn off at zero.

Changing the toggle or range leaves the image untouched. The combined slider adjusts only the selected display, without group synchronization. MacBento confirms the backlight before applying software dimming. Quitting removes software dimming and leaves the hardware level in place. XDR brightness expansion remains unavailable.

**键盘顶排媒体键 / Native media keys**

在“快捷键与启动 → 键盘顶排媒体键”选择硬件背光、软件调光或组合亮度。音量和静音单独启用。两项默认由 macOS 接收。开启需要辅助功能权限。看到“正在接收所选媒体键”后再试用。若已有其他工具接管同一按键，请只启用一款。

调节目标、步长和屏幕提示沿用自定快捷键。按住 ⇧⌥ 微调亮度和音量。其他组合键交给系统。静音长按只切换一次。若目标不支持所选方式，请改用其他通道或交还系统。关闭两项后立即释放事件源。

In Shortcuts and Launch, choose hardware, software or combined brightness under 键盘顶排媒体键. Volume and mute have a separate switch. Both default to macOS. Handling these keys requires Accessibility permission. Check the listening status before use. Avoid assigning the same keys to multiple apps.

Media keys use the same targets, steps and feedback as custom shortcuts. Hold Shift and Option together for fine brightness or volume adjustments. Other modifiers pass through. Holding mute toggles it once. If a target lacks the selected control, switch methods or return control to macOS. Disabling both options releases the event source.

**亮度与音量快捷键 / Brightness and volume shortcuts**

在“快捷键与启动 → 快捷键调节目标”中，音量和静音默认跟随当前声音输出。也可单独指定鼠标、焦点或主屏所在的外接显示器，或选择与声音输出同名的外屏。同名匹配使用 macOS 显示的名称，忽略大小写和首尾空格。自定快捷键和已接管的顶排按键共用此选择。

外屏需要支持 DDC/CI 音量或静音。按键时只读写该项，连按时合并相邻步长。找不到唯一外屏或设备不支持时，不改其他设备。音量键不切换声音输出，不联动显示器组。硬件响应尚待外屏实测。

In Shortcuts and Launch, volume and mute follow the current sound output by default. You can instead target the external display under the pointer, with the focused window, designated as main, or named after the current output. Name matching uses macOS labels, ignoring case and surrounding spaces. Custom shortcuts and enabled media keys share this setting.

Monitor controls need DDC/CI volume or mute support. Each key reads and verifies its own control. Adjacent volume steps can share one write. An ambiguous or unsupported target leaves other devices alone. This neither switches sound output nor syncs display groups. Physical monitor testing is pending.

录制时可单按 F1 至 F20，或配合 ⌃、⌥、⌘ 录入。按 Esc 取消，按删除键清除，按 Tab 离开。键盘顶排若默认控制媒体，请配合 Fn 发送功能键。同一组合只能绑定一个动作，不能占用系统保留组合。

Record F1 through F20 alone or use Control, Option or Command with another key. Escape cancels, Delete or Forward Delete clears, and Tab leaves the recorder. Use Fn if the top row normally controls media. Each shortcut binds one action. Reserved system shortcuts remain unavailable.

在“快捷键与启动”展开“调节步长”。默认全程 64 格，标准键每次 4 格，微调键每次 1 格。可设置 2 到 1024 格。搜索“微调”后，分别录制亮度和音量按键。硬件实际步长取决于设备精度。组合亮度键只调节已启用的屏幕。若当前位置显示“手动”，先在概览移动组合亮度滑块。

In Shortcuts, expand Adjustment Steps. The default range has 64 steps, with 4 per standard press and 1 per fine press. Choose 2 to 1024 steps. Search for 微调 to bind fine brightness and volume keys. Hardware precision varies. Combined brightness keys act only on enabled displays. If the position reads Manual, move the combined slider in Overview first.

在“快捷键与启动”中，可把提示放在鼠标所在屏幕、主屏或受调节屏幕。没有单一目标时，提示跟随鼠标。可选顶部居中、右上角或底部居中，可切换连续与 16 段进度条，并单独隐藏百分比。提示位置不会改变调节对象。

In Shortcuts, show feedback on the pointer, main or adjusted display. The adjusted-display option falls back to the pointer when no single display applies. Choose top center, top right or bottom center, a continuous or 16-segment bar and an optional percentage. Placement does not change the adjustment target.

在“快捷键与启动”选择亮度目标。默认跟随鼠标。焦点模式仅在多屏按键时查询窗口。读取其他应用窗口需要辅助功能权限。跨屏时选覆盖面积最大的屏幕。无法定位时不调节。选择所有屏幕时，按各自亮度调整一次。单屏硬件和软件亮度键沿用显示器组同步。组合亮度键不联动其他组员。分辨率、刷新率和 HiDPI 快捷键仍跟随鼠标。

Choose a brightness target in Shortcuts. The default follows the pointer. With multiple displays, focus mode queries the window only on a key press. Other apps’ windows require Accessibility access. The largest overlap wins. Missing focus leaves all displays unchanged. All-display mode adjusts each display once from its own level. Single-display hardware and software keys keep group synchronization. Combined brightness keys skip group synchronization. Resolution, refresh rate and HiDPI keys still follow the pointer.

**快速分屏 / Quick tiling**

在“快速分屏”点击“请求授权”，在系统设置的“辅助功能”中允许 MacBento。切到目标窗口，右键单击菜单栏图标，选择“快速分屏”。也可在“快捷键与启动”搜索“分屏”并录制按键。分屏页针对最近使用的其他应用。它不读取窗口标题。在“窗口微调”选择 8、32 或 64 点。按方向微移或直接贴边。放大和缩小同时调整宽高，已贴住的单边保持不动。若窗口超出可用区域，请先缩小。点“还原窗口”回到连续分屏前的位置。

开启“拖动分屏”后，先按住 ⇧ 再拖动前台窗口。默认四边预览半屏，四角预览四分之一屏。展开“自定边角区域”，可为八个区域分别选网格预设或关闭。替换预设后，下次拖动使用新选区。删除预设会关闭引用它的区域。先松鼠标应用，先松 ⇧ 取消。若系统平铺也已开启，出现预览后可在触碰边缘前松手。还原可回到拖动前的位置。默认关闭，关闭后移除鼠标监听。

在“快速分屏 → 双窗分屏”依次切换到两个应用，再回到面板。最近一次使用的应用为 ①，放在左边或上方。两扇窗口在 ① 所在的屏幕排列。“左大”和“右大”让一侧占三分之二。还可交换位置与大小，或成对还原。右键菜单与六个独立快捷键都可用。

首次只在菜单栏启动时，先展开“双窗分屏”，再切换应用。只有点按布局或触发快捷键后才访问窗口。第二扇窗口无法就位时会尝试撤回第一扇。手动移动或单独分屏后，旧的成对还原会失效。

展开“网格分屏”，设置 2 至 12 行和列。单击选一格，拖动框选多格。点“放入选区”才移动窗口。调整网格行列会清空选区。

框选后输入名称，点“保存选区”。可在“我的分屏预设”或菜单栏右键的“快速分屏”中套用。每条只保存名称和网格范围。换屏后会按当前屏幕和窗口间距重新计算。最多保存 32 条，替换和删除需要确认。

分屏避开菜单栏和程序坞。窗口间距为 0 至 32 点。跨屏按从左到右、再从上到下的顺序循环。连续分屏后可还原到起始位置，最多保留 20 个窗口的记录。全屏、最小化或限制尺寸的窗口会拒绝部分操作。

In Quick tiling, click 请求授权 (Request Access) and allow MacBento in Accessibility settings. Switch to the target window and right-click the menu bar icon to tile it. To bind keys, search for 分屏 under Shortcuts. The tiling page targets the last active external app without reading window titles. In 窗口微调, choose 8, 32 or 64 points. Nudge the window or move directly to an edge. Resizing changes both dimensions and keeps a single aligned edge fixed on each axis. Shrink oversized windows first. Click 还原窗口 to return to the start of the tiling sequence.

Enable 拖动分屏 (Drag to Tile), hold Shift and start dragging the foreground window. By default edges preview halves and corners preview quarters. Expand 自定边角区域 (Custom snap areas) to assign a grid preset to each edge or corner or disable it. Replacing a preset updates future drags. Removing a preset turns off its assigned areas. Release the mouse first to apply, or Shift first to cancel. With macOS tiling enabled, release once the preview appears before reaching the edge. Restore returns to the pre-drag position. Disabled by default. Turning this off removes the mouse monitor.

Switch between two apps and return to Quick Tiling → 双窗分屏. The most recent app goes on the left or top. Both windows use its display. Choose equal halves or give one side two thirds. Swap exchanges sizes and positions. Restore returns the pair to its starting frames. All six actions are available from the menu bar and as shortcuts.

After menu-only startup, expand 双窗分屏 before switching apps. MacBento accesses windows only when you invoke a layout. If the second window fails, it tries to undo the first move. Manually moving or independently tiling a window invalidates the previous paired restore.

Expand 网格分屏 (Grid) and set 2 to 12 rows and columns. Click one cell or drag across a rectangle. Choose 放入选区 to move the window. Changing grid dimensions clears the selection.

Name the selection and click 保存选区 (Save Selection). Apply it from My Presets or the menu bar’s Quick Tiling submenu. Up to 32 presets store only names and grid coordinates. Each use fits the current screen and gap. Replacing and deleting require confirmation.

Layouts use the space available around the menu bar and Dock. Set gaps from 0 to 32 points. Displays cycle from left to right and then top to bottom. Restore returns to the start of consecutive moves, keeping up to 20 windows in memory. Full-screen, minimized or size-constrained windows can reject moves.

声音页、调音单和菜单音量控件共用系统设备监听。最后一个界面关闭后，只有运行中或因系统睡眠暂停的音效保留监听。音量快捷键只读取当次所需的设备和音量。

The Sound panel, mixer sheet and menu volume controls share device listeners. After the last view closes, only active effects or effects suspended during system sleep retain them. Volume shortcuts read the device and level on demand.

**0.7.0 软件音效（实验功能）/ Software audio in 0.7.0 (experimental)**

1. 在“声音”中选择某个输出旁的“调音”。可先编辑并保存参数。点击“启用音效”并确认后，应用才接入系统音频。需要 macOS 14.2 或更高版本及[系统音频录制权限](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps)。只支持可核验的独立输出设备，要求单条双声道 Float32 音频流，不接入麦克风。音频只经过本机内存。
2. 选择硬件或软件音量。组合模式默认在低于 20% 时保留 5% 的硬件音量，用软件继续衰减。重叠区以切换点为中心。主音量和静音可以分别选择来源。菜单栏跟随默认输出。音量快捷键可单独指定外屏。已启动的音效始终绑定原设备。
3. 调节低音和高音，或切换独立的十段均衡器。另可设置声道增益、宽度、反相、滤波、压缩器和噪声门。暂停调音仍保留音量、静音和最终限幅。电平表显示数字信号强度。
4. **先调低硬件音量。** 停用、退出或音频路径中断后，软件衰减和静音会失效。每次启动应用后需要手动启用音效。设备切换格式后，先恢复兼容的立体声格式，再重新启动音效。

1. In Audio, choose 调音 (Tune) beside an output. Edit and save settings before connecting. Only confirming Enable starts a session. Requires macOS 14.2 or later and [system audio recording permission](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps). The current implementation accepts a verified output-only device with one stereo Float32 stream. It excludes microphones and keeps samples in local memory.
2. Select hardware or software volume. By default, combined mode holds hardware at 5% below the 20% crossover and attenuates in software. Overlap is centered on the crossover. Choose mute separately. The menu follows the default output. Volume keys can target a monitor separately. Active effects stay on the original device.
3. Use bass and treble or a separate ten-band EQ. Adjust channel gain, width, polarity, filters, compression and noise gating. Bypass retains volume, mute and final sample limiting. Meters show digital signal levels.
4. **Lower hardware volume first.** Stopping, quitting or losing the audio path can remove software attenuation and mute. Enable effects manually after each launch. After a format change, restore a supported stereo format and restart the session.

**排列和识别显示器 / Arrange and identify displays**

在“排列与镜像”中拖动屏幕，虚线框预览落点，黄线标出相邻边或对齐位置。可选 32、64 或 128 点网格。默认关闭，仅对本页生效。边缘和中心对齐优先于网格。按住 ⇧ 暂停对齐和网格，仍保持相邻且不重叠。拖动只改草稿，点试用才切换布局。也可在“参照屏对齐”选择两块独立桌面、方向与锚点。十二种贴边位置均可预览。位置被占用时不能更新草稿。已存布局按当前尺寸展示，改名保留保护。

点“识别显示器”显示三秒编号。按住 ⌥ 点按[排列画布](https://betterdisplay.pro/guide/interface-reference/app-menu/tools/move-displays/)中的一块屏幕可单独识别。实际镜像的副屏与来源共用提示。

Drag a display in Layout to see a dashed destination and yellow guides. Choose a 32, 64 or 128 point grid for the current page. The grid starts off. Edges and centers take priority. Hold Shift to skip alignment and grid snapping while keeping screens adjacent without overlap. Dragging edits the draft. Start a trial to change the desktop. Under 参照屏对齐 (Align to Display), choose two independent desktops, a side and an anchor. Preview twelve edge alignments. Occupied positions stay disabled. Saved layouts use current desktop sizes. Renaming preserves protection.

Choose Identify Displays to show numbers for three seconds or Option-click a screen to identify it individually. Mirrored displays share the source screen’s overlay.

**滑块与快捷键范围 / Slider and shortcut limits**

在“概览 → 缩放”展开“滑块与快捷键范围”。分别填写最小和最大桌面宽高，留空表示不限。可只填一项。点“保存范围”后，概览、菜单栏滑块、相邻档位键和连续选档键共用这台屏幕的范围。取消勾选并保存可暂停限制。

[缩放范围](https://betterdisplay.pro/guide/faq/scaling/limit-resolution-slider/)按桌面尺寸筛选已有模式。范围外的当前档位仍会显示。只剩当前档位时滑块隐藏。精确选择、收藏和系统缩放配置不受影响。百分比方向和估算基准沿用筛选前的档位。

Under Overview → Scaling, expand 滑块与快捷键范围. Enter any combination of minimum and maximum desktop widths and heights. Blank fields leave that side open. Save to limit the overview and menu sliders, adjacent size keys and held scale keys for this display. Uncheck and save to suspend the limits.

The current mode stays visible outside the range. With no alternative the slider hides. The full picker, favorites and system configuration stay available. Percentage direction and estimates use the unfiltered steps.

**分辨率收藏与往返 / Resolution favorites and previous mode**

在显示器的“概览 → 缩放”点星标，或在“浏览模式”中收藏。展开“分辨率收藏快捷键”，为这台屏幕指定最多五个编号。在“快捷键与启动”中搜索“分辨率收藏”并绑键。也可右键点按模式行直接指定编号。未收藏的模式会自动加星。点“收藏与系统模式”可跨筛选试用编号、默认、原生和半尺寸模式。移除或替换编号保留星标。取消星标会清除对应编号。缺席时保留标签，无法试用。桌面尺寸、渲染像素和刷新率必须全部匹配。

[显示模式快捷键](https://betterdisplay.pro/guide/interface-reference/settings/keyboard/shortcuts/)作用于指针所在屏幕。可试用系统默认、原生或原生半尺寸 HiDPI 模式。系统未标明尺寸、标志冲突或没有精确档位时保持原状。“切回上一次显示模式”在最近一次手动保留的前后两个模式间往返。只记本次运行，当前模式已改变时跳过。仍需在 15 秒内确认。

Star modes under Overview → Scaling or in the mode browser. Expand 分辨率收藏快捷键 to assign up to five slots per display. Search for 分辨率收藏 in Shortcuts and Launch to bind keys. Right-click a mode row to assign a slot and add a star in one step. Open 收藏与系统模式 to try numbered, default, native or half-size modes independently of filters. Clearing or replacing a slot keeps the star. Removing the star clears its slots. Unavailable modes keep their labels and cannot be applied. Desktop size, render size and refresh rate must match.

Mode shortcuts target the screen under the pointer. Preview the system default, native or half-native HiDPI resolution. A missing or ambiguous system flag or missing mode leaves the display unchanged. Switch Back alternates between the two modes in the last manually confirmed switch during this launch. It skips a screen whose current mode has changed. Each switch still requires confirmation within 15 seconds.

**连续选档 / Step through scale options**

在“快捷键与启动”搜索“连续选档”。左右两个按键沿当前缩放滑块移动。按住重复选档，经过当前、默认和原生尺寸时短暂停顿。松开约 1 秒后，只试用最后一档。连按可改选，回到原档不切换。移动指针不改变暂选屏幕。在另一屏重新按键会放弃上次选择。

只对独立且唤醒的屏幕生效。屏幕配置、缩放单位、桌面空间或用户会话变化，以及睡眠都会取消暂选。原有的“放大文字”和“增加显示空间”仍直接试用相邻档位。

Search for 连续选档 in Shortcuts and Launch. Bind left and right steps along the current slider. Hold to repeat with a brief pause at the current, default and native sizes. Only the last choice enters trial about one second after release. Tap again to revise or return to the original step to cancel. Moving the pointer keeps the original target. Pressing again on another screen starts over there.

Only awake, independent displays qualify. Display changes, scale unit changes, sleep, Space switches and session changes cancel the pending choice. The existing Larger Text and More Space keys still try the adjacent mode immediately.

**模式保护 / Display mode protection**

在显示器的“概览 → 缩放 → 模式保护”中，分别勾选分辨率或刷新率。两项默认关闭。勾选时保存当前值。通过 MacBento 确认的新模式、命令行和苹果快捷指令的成功切换会更新已勾选项。

- 启动、唤醒或桌面变化后，逐屏核对独立且已唤醒的桌面。分辨率同时匹配逻辑尺寸和渲染像素。未勾选项沿用当前值。身份重复、处于镜像或找不到精确组合时跳过。
- 需要恢复时先试用 15 秒。选择还原、超时或试用中退出，会停用该屏的分辨率和刷新率保护。按住 ⌥ 启动可停用所有模式、画面和布局保护。
- 在“高级 → 画面保护”独立勾选旋转角度或 HDR 状态。默认关闭。只展示可写或已勾选的项目。系统配置变化时优先试用恢复角度，再核对 HDR，最后核对分辨率与刷新率。画面保护每项单独确认，取消或超时只停用当前项。应用内确认、命令行或快捷指令复核成功后会更新已勾选的值。主屏、排列与镜像单独使用布局保护。

Open 概览 → 缩放 → 模式保护 (Overview → Scaling → Mode Protection). Resolution and refresh rate start off independently. Enabling either stores its current value. Confirmed changes in MacBento and verified changes from its CLI or Apple Shortcuts update only enabled properties.

- At launch, on wake and after desktop changes, MacBento checks awake, independent desktops one at a time. Resolution includes logical and pixel dimensions. Unprotected values stay at their current settings. Duplicate identities, mirroring and unavailable combinations are skipped.
- Recovery starts a 15-second preview. Reverting, timing out or quitting during recovery disables resolution and refresh rate protection for that display. Hold Option at launch to disable all mode, picture and layout protections.
- Under Advanced → 画面保护, protect rotation and HDR independently. Both default to off. Only supported or previously enabled settings appear. MacBento checks rotation first, then HDR, then resolution and refresh rate. Reverting or timing out a picture preview disables just that item. Confirmed in-app changes and verified CLI or Shortcuts changes update enabled values. Layout protection covers the main display, arrangement and mirroring separately.

**缩放显示单位 / Scale units**

在“概览”选择显示单位。桌面比例用当前桌面宽度除以默认桌面宽度。界面放大率用原生像素宽度除以当前桌面宽度。基准不明确时按可用档位估算，显示“≈”。仅更改单位不会切换模式。

同组档位达到 12 个后，概览和菜单栏的滑块一起显示百分比和分辨率。选择放大率时，越往右文字越大。档位更少时，概览只在单位旁显示百分比。键盘上的“放大文字”和“增加显示空间”保留原意。

Select a unit in Overview. Desktop percentage divides the logical width by the default desktop width. Magnification divides native pixel width by logical width. If the reference is unclear, ≈ marks an estimate derived from the available modes. Changing units alone never switches modes.

At 12 matching sizes or more, both sliders show percentages and resolution. With magnification selected, moving right enlarges text. With fewer steps the percentage appears only next to the unit in Overview. Larger Text and More Space keys keep their meanings.

**灵活缩放 / Flexible scaling**

![示例 4K 面板相邻放大率的实际尺寸 / Adjacent magnification steps on a sample 4K panel](Packaging/FineScaling.png)

[灵活缩放](https://betterdisplay.pro/guide/technical-reference/flexible-scaling/)按面板比例增加桌面尺寸。打开“自动生成缩放尺寸”，可选放大率间隔 1、2 或 5 个百分点。面板宽度对应 100%。以 3840 × 2160 面板为例，每隔 1 个百分点会生成 100% 至 300% 的 201 档请求。125% 对应 3072 × 1728 桌面。取整后的重复尺寸只保留一次。窄范围可改选固定宽度，每次最小 1 像素。旧草稿沿用原步长。

[Flexible scaling](https://betterdisplay.pro/guide/technical-reference/flexible-scaling/) adds desktop sizes at the panel’s aspect ratio. With automatic generation on, choose a magnification interval of 1, 2 or 5 percentage points. Panel width represents 100%. For a 3840 × 2160 panel the 1-point option requests 201 sizes from 100% through 300%, including 3072 × 1728 at 125%. Duplicate sizes collapse after rounding. For narrow ranges, fixed increments go down to a single pixel. Existing drafts keep their original step.

1. 在侧栏选择独立显示的内建屏或直连实体屏。打开“灵活缩放”。按未旋转的面板比例生成最多 256 个桌面尺寸。可自定范围、步长和显示名称。面板宽高只用于计算尺寸。
2. 先预览。最右列列出系统现有模式。导出只生成 XML 文件。编辑草稿不会切换分辨率。系统决定接受哪些请求。
3. “应用”和“移除配置”需要确认及管理员授权。它们会影响厂商和产品编号相同的所有屏幕。本工具只替换或移除自身写入且能完整识别的文件。卸载应用前请先移除配置。
4. 重启 Mac 后回到“灵活缩放”，点“刷新”和“逐项核对”。按 HiDPI、标准或缺失筛选已安装的尺寸。系统原有模式也算可用。“刷新”保留草稿。命令行可用 `--cli scaling main` 查询主屏。

1. Select an independent built-in panel or a directly connected physical display. Open 灵活缩放 (Flexible Scaling). Generate up to 256 desktop sizes using the unrotated aspect ratio. Customize bounds, step and display name. Panel dimensions only guide the calculation.
2. Preview first. The last column shows modes currently available in macOS. Export writes an XML file. Editing a draft leaves the active resolution unchanged. macOS decides which requests to accept.
3. Apply and Remove require confirmation and administrator authorization. Changes affect every display with the same vendor and product IDs. MacBento only replaces or removes its own verified, fully recognized files. Remove the configuration before uninstalling the app.
4. After restarting your Mac, return to Flexible Scaling. Click 刷新 (Refresh) and 逐项核对 (Inspect). Filter installed sizes by HiDPI, standard or missing modes. Existing system modes also count as available. Refresh preserves the draft. Use `--cli scaling main` to check the main display.

**按放大率查找 / Search by magnification**

在“概览 → 浏览模式”输入 `125% HiDPI`。按整数匹配放大率，输入 `125.0%` 则保留一位小数。缺少原生宽度时不猜测。勾选“仅已配置”只看本工具的已安装缩放配置与系统可用模式的交集。取消后重新勾选可重读文件。草稿不计入。

Type `125% HiDPI` in Overview → Browse Modes to match magnification rounded to a whole percent. Use `125.0%` for one decimal place. This requires a verified native width. Enable 仅已配置 (Configured only) to intersect available modes with the installed MacBento scaling file. Toggle it off and on to reload. Drafts are excluded.

- 在“概览”点“浏览模式”。输入桌面尺寸或渲染尺寸。宽高比、刷新率和渲染位深可多选。每组命中任一值，组间取交集。点“全部”清除该组。详情显示当前或选中模式的系统标志。位深取自系统模式描述。仅在每通道位数与 RGB 编码一致时显示。系统描述格式变化、读数缺失或同档冲突时显示未知。实际外屏信号另见“传输色彩”。点星标直接收藏。点“试用 15 秒”才会切换。
- 在“快捷键与启动”设置上一个或下一个收藏、切换 HiDPI、提高或降低刷新率。按键作用于指针所在的屏幕。独立的睡眠快捷键作用于全部显示器。
- In Overview, choose Browse Modes. Search by desktop or rendering size. Select multiple aspect ratios, refresh rates or rendering depths. Match any value in a group and all groups together. Choose 全部 (All) to clear a group. The summary shows system flags for the current or selected mode. Depth is shown only when the system mode description’s sample size and RGB encoding agree. Format changes, missing values or conflicting entries leave it unknown. See the link format panel for external signal data. Star a mode without switching. Use the 15-second preview to try it.
- Bind previous and next favorite, HiDPI toggle and refresh rate controls in Shortcuts. They target the screen under the pointer. A separate shortcut requests sleep for all displays.

**0.4.0 新增 / New in 0.4.0**

- 菜单栏用 AppKit 显示当前屏幕。手动选屏后，应用在本次运行中记住选择。屏幕列表变化时，菜单关闭，防止操作落到另一台设备。
- 在兼容的 MacBook 上，打开“高级”切换摄像头两侧的显示区域。系统须提供同宽、同密度、同刷新率的两个安全模式。15 秒内没有确认会还原。
- “色彩”页可按屏收藏五个已安装的 ICC 色彩配置。点击收藏先试用。暂停调色会保留软件亮度。
- 虚拟屏可按英寸或像素密度设置物理尺寸。按首选宽高的百分比生成最多 64 档。连接时应用核对首选模式，只对新建的虚拟屏尝试一次切换。系统可按整数像素密度返回尺寸。
- 在“画中画与串流”打开视频滤镜，分别调节各路输出。关闭滤镜保留参数，重置滤镜保留裁剪和三维色表。

- The AppKit menu remembers the chosen display for the session. It closes when the display list changes to keep gestures on the intended screen.
- On compatible MacBooks, use Advanced to include or exclude the area beside the camera. Both modes must be safe and share width, density and refresh rate. Unconfirmed changes revert after 15 seconds.
- Under Color, save five installed ICC profiles per display for quick previews. Pausing color adjustments preserves software brightness.
- Set a virtual display's diagonal in inches or its pixel density. Generate up to 64 percentage steps relative to its preferred mode. On connection the app checks the initial mode and tries to correct it once on the newly created virtual display. macOS may report dimensions at whole-number pixel densities.
- Adjust video filters per output under Picture in Picture. Disabling filters retains their settings. Resetting them preserves cropping and the 3D LUT.

**创建或复制虚拟屏 / Create or duplicate a virtual screen**

在虚拟屏的“更多操作”中选“复制为新配置”。原屏在线时也能复制。副本沿用尺寸、分辨率、刷新率和缩放档位，使用新序列号。默认不关联实体屏，关闭启动时连接。按回车仅保存，点取消不会改动配置。

Choose 复制为新配置 (Duplicate) from a virtual display’s menu, even while connected. The draft keeps dimensions, modes, refresh rates and scaling steps with a new serial number. Linked displays and automatic launch connections start disabled. Return saves without connecting. Cancel discards the draft.

打开“虚拟显示器 → 添加 → 匹配实体屏或自定宽高比”。选择原生尺寸明确的实体屏。部分 MacBook 可单独选摄像头下方的 16∶10 区域。也可输入比例和期望长边，例如 16∶9 和 1920 会得到 1920 × 1080。套用只改草稿。勾选关联并保存规则后，目标屏在线时会自动连接。[匹配与关联](https://betterdisplay.pro/guide/interface-reference/settings/displays/overview/create-virtual-screen/)

Open Virtual Displays → Add and expand 匹配实体屏或自定宽高比 (Match display or custom ratio). Choose a physical display with a verified native size. Supported MacBooks also offer the 16∶10 area below the camera. Or enter a ratio and desired long edge. For example, 16∶9 and 1920 give 1920 × 1080. Applying changes the draft only. Opt into linking and save the rule to connect automatically when that display is online. [Matching and association](https://betterdisplay.pro/guide/interface-reference/settings/displays/overview/create-virtual-screen/)

**虚拟屏档位 / Virtual screen steps**

编辑已断开的虚拟显示器，在“其他模式”里选“比例倍数”。起点和终点是首选尺寸的百分比。以 1920 × 1080 为例，步长设为 1 倍时，每档相差 16 × 9 像素。设置 80% 到 120% 可生成 49 个尺寸，含首选尺寸。范围内最多请求 64 档。自定模式优先。旧配置沿用百分比取整。保存后重新连接，系统决定可用档位。[比例与间隔](https://betterdisplay.pro/guide/faq/virtual-streaming/resolution-steps/)

Edit a disconnected virtual screen. Under Other Modes, choose 比例倍数 (Ratio multiples). Bounds are percentages of the preferred size. A multiplier of 1 at 1920 × 1080 spaces sizes by 16 × 9 pixels. An 80% to 120% range gives 49 sizes including the preferred one. Up to 64 steps can be requested. Custom modes take priority. Older configurations retain percentage rounding. Reconnect after saving. macOS determines which modes are available. [Ratio and spacing](https://betterdisplay.pro/guide/faq/virtual-streaming/resolution-steps/)

**从画中画定位指针 / Locate the pointer from picture in picture**

在播放独立整屏的画中画上按住 ⌘ 点按，或右键选择“将指针移到原屏此处”。指针会移到原屏对应位置，不会点击。定位会计入裁剪、旋转、镜像和缩放。暂停、鼠标穿透、窗口来源和黑边不支持定位。原屏位置或方向变化后请重新开始串流。[操作参考](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/picture-in-picture/)

In a live picture-in-picture view of an independent display, Command-click or choose 将指针移到原屏此处 from the context menu. This moves the pointer to the corresponding spot without clicking. Mapping accounts for cropping, rotation, flipping and scaling. It excludes paused or click-through views, window sources and black bars. Restart the stream after moving or rotating the source display. [Interaction reference](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/picture-in-picture/)

**画中画暂停 / Pause picture in picture**

在“本地输出”或右键画面选择“暂停”。每路保留一张独立画面。同来源的其他窗口继续播放。最后一路暂停时停止该来源的采集。点“继续”时复核权限、屏幕或窗口身份。失败时保留暂停画面。点“停止”释放窗口与画面。[画中画操作](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/picture-in-picture/)

Choose Pause under 本地输出 (Local outputs) or right-click the picture. Each paused output holds a separate frame. Other outputs sharing that source keep playing. Pausing the last one ends capture for that source. Resume checks permission and source identity again. A failed check keeps the frozen frame. Stop releases the window and image. [Picture-in-picture controls](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/picture-in-picture/)

**重开画中画 / Reopen picture in picture**

在“画中画与串流”中选一个整屏浮窗，填写名称后点“保存方案”。停止播放后，选择方案并点“打开画中画”。应用核对原屏身份和录屏权限。原屏未连接、休眠、处于镜像组或身份重复时不会改用其他屏幕。

方案保存原屏标识、帧率、长边上限、指针选项和下列画面预设参数。仅手动重开，不保存画面帧、窗口标题、路径或浮窗位置。

Select a floating whole-display output, enter a name and click 保存方案 (Save setup). After stopping playback, select the setup and click 打开画中画 (Open picture in picture). MacBento checks recording permission and the original display. It stops if the display is disconnected, asleep, mirrored or ambiguous.

Setups store the display UUID, frame rate, longest edge, pointer preference and the picture settings below. They start only on request. Frames, window titles, file paths and floating window positions are omitted.

**画中画预设 / Picture-in-picture presets**

选择正在播放的输出。填写名称并点“保存当前画面设置”。在其他播放窗口选择并套用预设，可复用裁剪、缩放、对齐、旋转、翻转和视频滤镜。窗口位置、鼠标穿透、基础调色与三维色表保持原样。替换和删除需要确认。最多 32 条，每个名称最多 40 字。预设不记录窗口标题、来源、图像或文件路径。

Choose a playing output, enter a name and click 保存当前画面设置 (Save picture settings). Apply it to another output to reuse the crop, scale, alignment, rotation, flips and video filters. Window position, click-through, basic color settings and the 3D LUT stay intact. Replace and Delete require confirmation. Up to 32 presets with 40-character names are stored locally. Presets omit window titles, sources, frames and file paths.

**常用设置 / Common settings**

1. 在“快捷键与启动”分别录制提高和降低内建屏亮度的组合键。指针留在外接屏时，这对按键仍控制内建屏。已有背光同步组的成员会跟随变化。
2. 在“虚拟显示器”选择关联屏幕。可在任一或全部关联屏在线时连接。条件失效只会断开自动建立的连接。手动断开后，应用等条件再次满足才重连。
3. 浮窗穿透后，鼠标点击会落在它下面的窗口。切回本应用按 ⌥⌘R 恢复全部串流窗口，或在“画中画与串流”中单独恢复。画面裁剪只改变输出，采集范围保持不变。离开页面会清空候选窗口清单、选择和裁剪预览。已启动的串流继续播放。

1. Under Shortcuts, record keys to raise and lower the built-in backlight. They target the panel even with the pointer on another screen. Enabled backlight groups still apply.
2. Link a virtual display to physical screens. Connect when any or all are present. Losing the condition releases only automatic connections. After manual disconnection the rule waits for a new match.
3. Click-through sends clicks to the window below. Bring this app forward and press ⌥⌘R to restore all streams, or restore one output in Picture in Picture. Cropping affects the output only. The capture still covers the selected source. Leaving the page clears candidate windows, selection and crop previews. Active streams keep playing.

**内建屏与恢复 / Built-in displays and recovery**

- “模拟合盖”默认关闭。在侧栏选内建屏，打开“高级”。如果内屏没有独立桌面，直接在内建屏页面操作。
- 开启后，应用读取铰链角度。连续两次读到 0° 才按合盖执行。连接独立且已点亮的外接实体屏时，只断开内建屏。镜像、休眠或无法确认身份的外屏会让自动关屏暂停。
- “无外接屏时让内屏睡眠”默认不勾选。从旧版升级也要单独选择。只有内屏时，默认保持屏幕原状。若勾选，合盖只让显示器睡眠，电脑继续运行。收到屏幕唤醒通知后，应用重新核对角度和屏幕状态。
- 只有内屏在线、未勾选睡眠且角度页不可见时，确认开合状态并完成恢复后，应用会释放传感器。屏幕配置变化、打开角度页、切换睡眠选项或手动检测时，应用重新取样。
- 开盖或停用时，只恢复本功能关闭的屏幕。合盖时拔掉最后一台外屏，应用先恢复自己关闭的内屏。只有勾选睡眠选项后，才会请求内屏睡眠。角度缺失时不自动关屏。该功能只在应用运行时生效，不修改系统睡眠策略。
- Simulated lid closure is off by default. Select the built-in display in the sidebar and open Advanced. If the panel has no independent desktop, use the switch directly on its page.
- Two consecutive 0° readings trigger the rule. With an active independent physical monitor, the app disconnects only the built-in panel. Mirrored, sleeping or unidentified external displays suspend automatic shutoff.
- Sleep the internal display without an external monitor is a separate checkbox. It starts unchecked, including on upgrades. With only the internal panel, closing the lid leaves its state unchanged by default. Opt in to request display sleep while the Mac keeps running. After a display wake, MacBento rechecks the hinge and display state.
- With only the built-in panel online, sleep unchecked and the angle view hidden, the app releases the sensor after confirming the lid state and completing any restoration. A display change, opening the angle view, changing the sleep option or a manual check triggers fresh readings.
- Opening the lid or disabling the feature restores only what this feature turned off. Unplugging the last external monitor while closed restores the panel if this feature disconnected it. Only the separate opt-in permits a subsequent sleep request. Missing angles never trigger shutoff. The app must be running. System sleep preferences are unchanged.

- 应用只在你点“重新连接”后尝试点亮原本离线的内建屏。系统必须仍能识别屏幕。重连会改变桌面布局。应用退出后，系统可撤销此次重连。
- A previously offline panel stays off until you choose Reconnect. macOS must still identify the panel. Reconnection changes the desktop layout and may revert on app exit.

- 按 ⌥⌘0 取消未确认的分辨率切换，并撤销临时调光与色彩调节。正常退出也会还原。硬件值、用户选定的 ICC、夜览和原彩显示由设备或系统保留。
- 切换输入源会中断当前画面。请先确认能通过显示器按键切回。两款工具同时控制同一屏幕会互相覆盖。
- Press ⌥⌘0 to cancel a pending resolution change and clear temporary dimming and color adjustments. Normal exit does the same. Hardware settings, selected ICC profiles, Night Shift and True Tone persist.
- Switching input can interrupt the picture. Check how to switch back using the monitor buttons first. Two utilities controlling one monitor can overwrite each other's changes.

## 自动化 / Automation

可在普通命令末尾添加 `-json`，也可传入 `json -request='{"commands":["get"],"parameters":{"displayWithMainStatus":null,"resolution":null}}'`。两种写法都返回逐项结果。支持单条读取、设置、切换及写入后读回。见[结构化请求与输出](Sources/MacBento/Commands/README.md)。

Append `-json` to an ordinary command or supply `json -request` with the object above. Both return itemized results. Supported operations include get, set, toggle and a set followed by a readback. See [structured requests and responses](Sources/MacBento/Commands/README.md).

```sh
app=dist/MacBento.app/Contents/MacOS/MacBento
"$app" --help
"$app" --cli list
"$app" --cli lid
"$app" --cli scaling main
"$app" get -lidAngle -lidClosed
"$app" get -resolution -hiDPI -refreshRate
"$app" get -displayWithMouse -name -connected
"$app" get -name -main -mirror -placement
"$app" get -type=Display -builtIn=on -name -connected
"$app" get -colorProfileURL
"$app" get -nightShift -nightShiftValue -trueTone
"$app" --cli modes DISPLAY
"$app" --cli hardware DISPLAY
```

用列表里的显示器编号或 UUID 替换 `DISPLAY`。查询离线内建屏时，用 `get -identifiers` 查找编号。`--cli set` 和 `set` 可以写入单台设备的硬件值。写入后请再次读取确认。以 `--mcp` 启动本地标准输入输出服务，提供五个只读工具。重复查询主屏可在同一会话调用 `get_main_mode`。单次查询使用 `--cli main-mode`。

Replace `DISPLAY` with the ID or UUID from the list. Use `get -identifiers` to locate an offline built-in panel. Both `--cli set` and `set` can write a single device setting. Read back to verify. Launch with `--mcp` for five read-only tools over local standard I/O. Use `get_main_mode` repeatedly in one session or `--cli main-mode` for a single snapshot.

`list_displays` · `list_modes` · `get_hardware` · `get_edid` · `get_main_mode`

`-mirror` 查询屏幕是否加入镜像组。`-placement` 给出全局坐标。`get -identifier=productName` 读取显示器产品名。内屏缺少识别数据时，读取系统记录的产品名。该名称与桌面名称分开。`-productName` 和 `-productNameLike` 仅用于查询。

`-mirror` reports mirror group membership. `-placement` returns global coordinates. `get -identifier=productName` reads the display product name. For an internal panel without EDID, it queries the system product label separately from the desktop name. The exact and partial filters `-productName` and `-productNameLike` are read-only.

内屏在线时，用 `get -builtIn=on -connected -asleep` 区分连接和睡眠。`on,on` 表示仍连接、已睡眠。已断开的屏幕没有睡眠读数。此命令不会唤醒屏幕。

For an online internal panel, `get -builtIn=on -connected -asleep` returns `on,on` when connected and asleep. Disconnected panels have no sleep reading. The query leaves the display asleep.

[命令参数与示例 / Command reference and examples](Sources/MacBento/Commands/README.md)

`set -UUID=… -hdr=on`、`set -UUID=… -rotation=90` 和 `set -UUID=… -offset -rotation=-90` 分别开启 HDR、设定角度和相对旋转。仅限受支持的独立屏。每次写入后连续复核两次。

Use these commands to enable HDR, set an absolute angle or turn relative to the current angle. Each requires a supported independent display. MacBento checks two consecutive readings after each write.

`get -colorDepth` 只读当前模式每通道渲染位数。`get -displayModeList -json` 另列逐档位深、原生与默认标志。`get -displayModeNumber` 查询主屏在本次模式列表中的编号。按编号切换前，请先[重查对应屏幕的列表](Sources/MacBento/Commands/README.md)。

Use `get -colorDepth` to read bits per rendered channel. `get -displayModeList -json` includes per-mode depths and native and default flags. Use `get -displayModeNumber` for the main display’s current list index. Recheck the target display’s [mode list](Sources/MacBento/Commands/README.md) before switching by index.

`set -UUID=… -resolution=1920x1080 -hiDPI=on -refreshRate=60Hz` 立即切换指定屏幕。可省略任意一项以保留当前值。命令行不显示试用窗口。读回不符时尝试恢复原模式。

This command immediately switches the specified display. Omit individual mode options to keep their current values. The CLI has no preview window. It attempts to restore the previous mode if verification fails.

## 权限与边界 / Permissions and limitations

- 读取画中画来源时才请求录屏权限。视频帧只在内存中传递。本地串流支持多路视频，不含声音。相同采集参数可复用画面。EDID 可含硬件序列号，公开分享前请检查。
- 仅连接手动指定的私网地址。Yamaha 与 Philips 使用明文 HTTP。LG 与三星默认验证加密连接，旧设备可手动选择明文。配对凭据保存在系统钥匙串。仅在可信局域网内使用。
- ICC 生成只支持矩阵型 RGB 配置。绕过 ColorSync 的应用和部分 HDR 画面不会应用这类调整。
- 部分硬件和虚拟屏功能依赖非公开系统接口。系统升级、转接器和显示器固件会影响可用性。
- 缩放配置的安装、更新和移除已在临时目录中测试。管理员授权、写入系统目录和重启后实体屏新增模式尚未实测。
- 软件音效已用合成音频测试。权限弹窗、实际回放、设备兼容性与端到端延迟尚未实测。没有将音效与显示器的 DDC 音量联动。
- 顶排媒体键已用合成系统事件验证。未在授权后的真实键盘上验证拦截和连按。电量提醒使用模拟权限和通知，未实发。
- 分屏用合成窗口验证，截屏和录屏已验证参数、选区和模拟授权。用合成影片核验音轨。未测试真实麦克风与权限弹窗。未移动其他应用的窗口，未采集真实桌面。图片识别用内存中的中英文测试图验证。
- 实体屏只可切换系统实际提供的档位。尚缺持续 XDR 超亮、跨传输曲线的色彩格式切换、全桌面三维色表、完整电视协议、复杂自动化与多语言界面等功能。
- Reading capture sources requests screen recording access. Frames stay in memory. Local video outputs can share matching captures. Streaming carries no audio. EDID can contain serial numbers. Review before sharing.
- Only manually entered private addresses are used. Yamaha and Philips use plain HTTP. LG and Samsung default to verified encrypted connections, with an optional plaintext mode for legacy devices. Pairing credentials use Keychain. Use a trusted LAN.
- ICC generation requires a matrix RGB profile. Apps bypassing ColorSync and some HDR content skip these adjustments.
- Some hardware and virtual display features depend on private system APIs. Compatibility varies by OS, adapter and monitor firmware.
- Scaling installation, updates and removal were tested in a temporary directory. Administrator authorization, writes to the system directory and new physical display modes after a restart remain unverified.
- Audio tests use synthetic samples. The permission prompt, real playback, hardware compatibility and end-to-end latency remain unverified. Display DDC volume is separate from the software audio path.
- Media keys use synthetic system events in tests. Real keyboard interception and repeats after authorization remain unverified. Battery alerts use simulated authorization and delivery in tests.
- Tiling tests use simulated windows. Capture tests cover arguments, region geometry, simulated permission and synthetic movies with and without audio. Microphone capture and live permission prompts remain unverified. Moving other apps’ windows and recording a real desktop remain unverified. Text recognition was tested on a synthetic Chinese and English image.
- Physical displays can switch only to modes exposed by macOS. Remaining gaps include sustained XDR brightness expansion, switching between transfer functions through signal formats, desktop-wide 3D LUTs, broader TV protocols, advanced automation and localization.

## 实机测试 / Live test

已合盖并使用外接屏时，可单独运行只读识别测试。它检查内屏页面是否识别合盖，不发送睡眠命令。

With the lid closed and an external monitor in use, run this read-only test to check lid detection. It sends no sleep commands.

```sh
MACBENTO_TEST_CLOSED_LID=1 swift test --filter AdvancedTests.testClosedLidWithExternalDesktop
```

只连接内屏并已合盖时，可从现有远程会话只读核对铰链和屏幕状态。按当前状态选择一条命令。第一条验证内屏保持唤醒。第二条仅在已选择睡眠且内屏确实睡眠时使用。

With only the internal panel and the lid closed, use an existing remote session. Run the first command for an awake panel. Use the second only for a sleeping panel after opting in. Both tests are read-only.

```sh
MACBENTO_TEST_AWAKE_LID=1 swift test --filter AdvancedTests.testClosedLidLeavesOnlyPanelAwake
MACBENTO_TEST_SLEEPING_LID=1 swift test --filter AdvancedTests.testClosedLidWithoutExternalDesktop
```

默认测试不切换屏幕。下列命令短暂增加一个 27 英寸虚拟桌面。它用快捷指令共用的连接逻辑核对离线、连接、重复连接和断开。它核对设备类型、像素密度和首选模式。按 16∶9 验证 1024 至 1280 宽的 17 档。验证 200% 至 205% 六档后，按 203% 查找、切换并还原 HiDPI 模式。用 JSON 命令切换并读回模式，逐项核对屏幕编号与 UUID。最后断开虚拟屏。测试同时检查整屏目标在改尺寸和断开后失效。只生成录屏参数，不采集画面。桌面排列会短暂变化。

The default tests leave display modes alone. The command below briefly adds a 27-inch virtual desktop. It exercises the Shortcuts connection logic from offline through repeated connection and disconnection. It checks device type, pixel density, the preferred mode, 17 exact 16∶9 steps from 1024 to 1280 pixels wide and six magnification levels from 200% to 205%. It looks up 203%, switches modes, restores the initial mode and checks display IDs and UUIDs on a JSON mode change and readback before disconnecting. It also checks that changing the dimensions or disconnecting the display invalidates a prior capture target. It builds recording arguments without capturing any content. Desktop layout changes briefly.

```sh
MACBENTO_TEST_VIRTUAL=1 swift test --filter LiveVirtualTests
```
