# 命令行与本地 MCP / CLI and local MCP

从应用包内直接调用可执行文件。以下示例只读。
Run the executable inside the app bundle. The examples below are read-only.

```sh
OBD="/Applications/OpenBetterDisplay.app/Contents/MacOS/OpenBetterDisplay"
"$OBD" --help
"$OBD" --cli list
"$OBD" --cli read main resolution hiDPI refreshRate
"$OBD" get -displayWithMainStatus -resolution -hiDPI -refreshRate
```

## 脚本 / Scripts

以 `--cli list` 返回的编号或 UUID 替换 `DISPLAY`。编号会随连接变化。
Replace `DISPLAY` with an ID or UUID from `--cli list`. IDs can change after reconnection.

| 命令 / Command | 输出 / Output |
| --- | --- |
| `--cli list` | 活动桌面的 JSON 数组 / JSON array of active desktops |
| `--cli resolution` | 主屏逻辑分辨率 / Main screen logical resolution |
| `--cli modes DISPLAY` | 模式数组，刷新率单位为毫赫兹 / JSON array of modes with millihertz refresh rates |
| `--cli hardware DISPLAY` | 硬件读数 JSON，百分数为 0–100。缺失值省略 / Hardware JSON with percentages from 0 to 100. Unknown values are omitted |
| `--cli edid DISPLAY` | 含 Base64 字段的 JSON 对象 / JSON object with a `base64` field |
| `--cli read DISPLAY KEY [KEY ...]` | 接受下表属性，亦可用 `main` 选主屏。按顺序用逗号分隔 / Accepts the properties below and `main` for the primary screen. Outputs values in order, separated by commas |

## 查询 / Queries

兼容部分 BetterDisplay 5.3.3 的 `get` 与 `set` 语法。未实现的参数会报错。
Supports a subset of BetterDisplay 5.3.3 `get` and `set` syntax. Unsupported options return an error.

`get [TARGET] -KEY [-KEY ...]` 接受单横线或双横线。
Use single or double hyphens. Choose one target.

| 目标 / Target | 选择 / Selection |
| --- | --- |
| `-displayWithMainStatus` | 主屏。省略目标时默认使用主屏 / Main display, the default target |
| `-displayWithMouse` | 鼠标指针所在的桌面 / Desktop under the pointer |
| `-vendor=1552`, `-model=…`, `-serial=…` | 按十进制硬件编号匹配 / Match a nonzero decimal hardware identifier |
| `-displayWithNonMainStatus` | 其他活动桌面 / Other active desktops |
| `-displayID=3` 或 / or `-UUID=…` | 系统编号或 UUID / System ID or UUID |
| `-name="Desk Monitor"` | 系统显示名称完全匹配 / Exact macOS display name |
| `-nameLike=desk` 或 / or `-n=desk` | 名称包含此文本，忽略大小写 / Case-insensitive substring |

| 属性 / Properties | 读数 / Readings |
| --- | --- |
| `resolution`, `pixelResolution`, `hiDPI`, `refreshRate` | 逻辑尺寸、渲染尺寸、HiDPI 与刷新率 / Logical size, render size, HiDPI and refresh rate |
| `hdr`, `rotation`, `main`, `connected`, `placement` | 系统状态，布尔值为 `on` 或 `off` / System state. Boolean values are `on` or `off` |
| `name`, `UUID`, `displayID`, `vendor`, `model`, `serial` | 设备标识。也可用 `get -identifier=name` / Device identifiers. Also accepts `get -identifier=name` |
| `identifiers` | 逗号分隔的设备对象。`get -identifiers` 列出活动桌面和系统仍能识别的离线内建屏 / Comma-separated objects include active desktops and a missing built-in panel if macOS still identifies it |
| `displayModeList`, `refreshRateList` | 系统公开的模式或当前尺寸的刷新率 / Available modes or rates at the current size |
| `brightness`, `hardwareBrightness`, `volume`, `hardwareVolume`, `hardwareContrast` | 硬件水平为 0–1，音量指显示器扬声器 / Hardware levels from 0 to 1. Volume targets the monitor speakers |
| `redHardwareGain`, `redHardwareBlackLevel` | 红色增益、黑电平。绿色和蓝色改用 `green` 或 `blue` 前缀 / Red gain and black level. Use `green` or `blue` for other channels |
| `mute`, `inputSource`, `inputSourceList` | 静音、当前输入编号和设备声明的输入 / Mute, active input code and advertised inputs |
| `autoBrightness`, `brightnessNits`, `ambientLight` | 自动亮度、物理亮度（尼特）、环境光（勒克斯）。缺失时报错 / Automatic brightness, physical nits and lux. Missing readings return an error |
| `appleBrightnessReport` | 苹果屏幕实测值 JSON，省略未知项 / Apple display JSON report with unknown readings omitted |
| `osEDID` | 系统保存的 EDID，Base64 编码 / System EDID in Base64 |
| `i2cEDID`, `EDIDReport` | 读取 Base64 数据或解析报告。含设备标识 / Base64 EDID or decoded report. Includes device identifiers |
| `ddcCapabilities`, `ddcCapabilitiesString` | 设备声明的控制码或原文 / Advertised control codes or raw capabilities |

使用 `get -ddc -vcp=0x10` 读取控制码当前原始值。接受十进制或十六进制编号。
Use `get -ddc -vcp=0x10` for the raw current value of a decimal or hexadecimal DDC code.

内建屏缺席时，先用 `get -identifiers` 查编号。例如，若编号为 1，用 `get -displayID=1 -name -connected` 查询。仅可查询身份和连接状态。需要调节亮度时，请先在窗口内重新连接。

When the panel is missing, find its ID with `get -identifiers`. If the ID is 1, use `get -displayID=1 -name -connected`. Only identity and connection status are available. Reconnect in the app before adjusting brightness.

## 系统色彩 / System color

这些命令影响全局设置。省略屏幕选择器。可一次查询多项。修改时只指定一项，系统确认后才返回成功。

These are system-wide settings. Omit the display selector. Query multiple fields together. Each write changes one setting and checks the result.

```sh
"$OBD" get -nightShift -nightShiftValue -trueTone
```

用 `set -nightShift=on` 或 `set -trueTone=off` 写入开关。用 `toggle -nightShift` 或 `toggle -trueTone` 切换状态。用 `set -nightShiftValue=50%` 设置暖度。

Use `set -nightShift=on` or `set -trueTone=off` for explicit changes. Use `toggle -nightShift` or `toggle -trueTone` to invert a switch. Set warmth using `set -nightShiftValue=50%` or a fraction from 0 to 1.

## 硬件写入 / Hardware writes

写入前须选中唯一屏幕。一次只写一个值。
Select exactly one screen. Each invocation writes one setting.

- `--cli set DISPLAY brightness|contrast|volume INTEGER` 使用整数 0–100。Use integer percentages from 0 to 100.
- `--cli set DISPLAY input CODE` 使用十进制编号 1–255。Use a decimal input code from 1 to 255.
- `set TARGET -hardwareBrightness=0.8` 也可写 `-hardwareBrightness=80%` 或 `-hardwareBrightness -value=0.8`。Use a fraction or a percentage for any hardware level listed above.
- `set TARGET -autoBrightness=on` 改变受支持苹果屏的自动亮度。Use `on` or `off` to control automatic brightness on a supported Apple display.
- `set TARGET -mute=on` 与 `-mute=off` 控制静音。Use `on` or `off` for mute.
- `set TARGET -changeInputSource=CODE` 切换信号源，会中断当前画面。Changing inputs interrupts the current picture.

`submitted` 表示发送成功。再次读取以核实。系统显示模式、任意 DDC 写入及恢复出厂设置均未开放。
A successful submission needs readback for confirmation. Display mode changes, arbitrary DDC writes and factory resets are unavailable.

## 本地 MCP / Local MCP

以 `--mcp` 启动标准输入输出服务。仅提供 `list_displays`、`list_modes`、`get_hardware`、`get_edid`。
除第一项外，工具都需要字符串参数 `display`。只向可信客户端提供 EDID。
Launch with `--mcp` over standard input and output. The four tools above are read-only.
All tools except `list_displays` require a string `display` argument. Share EDID only with trusted clients.
