# 命令行与本地 MCP / CLI and local MCP

从应用包内直接调用可执行文件。以下示例只读。
Run the executable inside the app bundle. The examples below are read-only.

```sh
MACBENTO="/Applications/MacBento.app/Contents/MacOS/MacBento"
"$MACBENTO" --help
"$MACBENTO" --cli list
"$MACBENTO" --cli read main resolution hiDPI refreshRate
"$MACBENTO" get -displayWithMainStatus -resolution -hiDPI -refreshRate
```

## 脚本 / Scripts

以 `--cli list` 返回的编号或 UUID 替换 `DISPLAY`。编号会随连接变化。
Replace `DISPLAY` with an ID or UUID from `--cli list`. IDs can change after reconnection.

| 命令 / Command | 输出 / Output |
| --- | --- |
| `--cli list` | 活动桌面的 JSON 数组 / JSON array of active desktops |
| `--cli lid` | 合盖诊断 JSON / Lid diagnostic JSON |
| `--cli resolution` | 主屏逻辑分辨率 / Main screen logical resolution |
| `--cli modes DISPLAY` | 模式数组，刷新率单位为毫赫兹 / JSON array of modes with millihertz refresh rates |
| `--cli scaling DISPLAY` | 缩放目标 JSON，可用 `main` 选主屏 / Scaling target JSON, accepts `main` |
| `--cli scaling DISPLAY PLAN.json` | 只向标准输出写覆盖文件 XML / Display override XML on stdout only |
| `--cli hardware DISPLAY` | 硬件读数 JSON，百分数为 0–100。缺失值省略 / Hardware JSON with percentages from 0 to 100. Unknown values are omitted |
| `--cli edid DISPLAY` | 含 Base64 字段的 JSON 对象 / JSON object with a `base64` field |
| `--cli read DISPLAY KEY [KEY ...]` | 接受下表属性，亦可用 `main` 选主屏。按顺序用逗号分隔 / Accepts the properties below and `main` for the primary screen. Outputs values in order, separated by commas |

### 主屏当前模式 / Current mode of the main display

`get` 省略目标或仅指定 `-displayWithMainStatus` 时，与 `--cli read main` 共用同一条读取路径。
普通文本命令只查 `resolution`、`pixelResolution`、`hiDPI`、`refreshRate` 中的一项或多项时，命令只读取一次主屏当前模式，跳过桌面枚举。
结果保留属性顺序和重复项。读取主屏的其他属性或请求 JSON 时，命令会核对系统桌面名称和身份，跳过副屏模式。组合筛选、写入和读回仍检查全部桌面。

`get` with no selector or only `-displayWithMainStatus` uses the same lookup as `--cli read main`.
Plain text queries limited to `resolution`, `pixelResolution`, `hiDPI` and `refreshRate` read the current main display mode once and skip desktop enumeration.
Output preserves order and repeated fields. Other main-display reads and JSON queries keep the system desktop name and identity while skipping secondary modes. Combined selectors, writes and readback still inspect all desktops.

```sh
"$MACBENTO" get -displayWithMainStatus -resolution
"$MACBENTO" --cli read main resolution pixelResolution hiDPI refreshRate
```

## 结构化请求与输出 / Structured requests and responses

使用 [BetterDisplay JSON 语法](https://betterdisplay.pro/guide/integration/json-input/)传入一个请求。也可在普通命令后加一次 `-json`。这两个入口都返回结构化结果。参数名省略前导连字符。值只能是字符串，无值标记用 `null`。不要重复参数、嵌套命令或在对象之外添加选择器。

Send one request using the [BetterDisplay JSON syntax](https://betterdisplay.pro/guide/integration/json-input/) or append one bare `-json` flag to an ordinary command. Both produce structured results. Omit leading hyphens in parameter names. Use strings for values and `null` for flags. Duplicate parameters, nested commands and extra selectors outside the object are rejected.

```sh
"$MACBENTO" json -request='{"requestID":"demo","commands":["get"],"parameters":{"displayWithMainStatus":null,"resolution":null,"hiDPI":null}}'
"$MACBENTO" get -displayWithMainStatus -resolution -hiDPI -json
"$MACBENTO" get -lidAngle -lidClosed -json
```

支持本页已有的 `get`、`set`、`toggle`，以及 `["set","get"]`。组合操作先写一次再读回。屏幕写入要求唯一目标。读回时原屏编号和 UUID 必须都匹配。硬件已提交不代表硬件已接受。此入口不创建虚拟屏，不接受远程调用，也不执行任意命令。

Supported operations are the existing `get`, `set` and `toggle` commands and `["set","get"]`. The latter submits once and reads back. Display writes require one target. Readback requires the original display ID and UUID. A submitted hardware request does not guarantee application. This entry point does not create virtual displays, accept remote requests or execute arbitrary commands.

响应按原参数顺序列出每块屏幕的 `results`。检查 `summary` 中的成功、失败和跳过项，再读取 `legacy.payload` 的文本。请求可带 `requestID` 或 `uuid`。MacBento 使用 macOS 的显示器编号和 UUID，不提供其他应用的 `tagID`。即使失败也向标准输出写 JSON。退出码 0 表示全部成功，1 表示执行失败，2 表示请求无效。

The response lists each display’s `results` in parameter order. Check `summary` for successes, failures and skipped items before using the text in `legacy.payload`. Requests may include `requestID` or `uuid`. MacBento uses macOS display IDs and UUIDs and has no external app `tagID`. Output goes to stdout even on failure. Exit codes are 0 for full success, 1 for execution failure and 2 for an invalid request.

## 缩放预览 / Scaling preview

先选一台活动的直连屏。镜像、虚拟屏或无法核实的连接会报错。
使用方案文件时，命令读取同一屏幕的型号并输出 XML。它不会安装文件、请求管理员权限或切换模式。MCP 不读取方案文件。

Choose one active, directly connected display. Mirroring, virtual screens and unverified connections return an error.
With a plan file, the command uses that display’s model to generate XML on stdout.
It never installs the file, requests administrator privileges or switches modes. MCP cannot read plans.

```sh
"$MACBENTO" --cli scaling main
"$MACBENTO" --cli scaling main plan.json
```

查询结果包含 `displayID`、`name`、十进制厂商和产品编号 `vendor`、`product`。
`native` 是面板未旋转时的像素尺寸，如 `3840x2160`。读数不唯一时返回 `null`。
`rotated` 表示屏幕旋转了 90° 或 270°。
`matchingNames` 列出其他符合条件的同型号桌面。
同型号共用目标路径 `installPath`。路径不代表文件已经存在。

The report includes `displayID`, `name` and decimal `vendor` and `product` IDs.
`native` is the unrotated panel size in pixels, such as `3840x2160`, or `null` without a unique reading.
`rotated` indicates a 90° or 270° rotation. `matchingNames` lists other eligible desktops of the same model.
All displays of that model share `installPath`. The path does not indicate whether the file exists.

`installation` 有三个值。未安装返回 `absent`，无法核验返回 `conflict`，核验通过返回 `managed`。
仅 `managed` 包含 `availability`。按未旋转的桌面尺寸查看 `sizes`。
每行的 `hiDPI` 和 `standard` 分别标注两种密度。已提供为 `true`，缺失为 `false`，未请求为 `null`。
`missing` 按密度计数。`unknown` 单列未识别条目。`readOnly` 表示界面禁止覆盖或移除。

`installation` reports `absent` for no file, `conflict` for an unverified file and `managed` for a verified one.
Only `managed` includes `availability`. Its `sizes` list uses unrotated desktop dimensions.
For each size, `hiDPI` and `standard` are `true` for available, `false` for missing and `null` for unrequested.
`missing` counts requested densities separately. `unknown` counts unrecognized entries. `readOnly` disables replacement and removal in the app.

将下列方案保存为 `plan.json`。尺寸按未旋转的方向填写。
Save this example as `plan.json`. Enter all sizes in the unrotated orientation.

```json
{
  "flexible": true,
  "minimum": "1280x720",
  "maximum": "1920x1080",
  "step": 320,
  "custom": ["2048x1152"],
  "includeStandard": false,
  "name": "Desk"
}
```

- `flexible` 默认关闭。开启后，按面板宽高比生成逻辑尺寸。若 `native` 为 `null`，加上实际像素尺寸，如 `"panel": "3840x2160"`。
- `minimum` 和 `maximum` 限定逻辑宽高。`step` 是宽度步长，默认 32。默认宽度从面板宽度的三分之一到全宽。区间须容纳至少两个尺寸。
- `magnificationStep` 按放大率每 1、2 或 5 个百分点生成一档。不要同时填写 `step`。例如 `{"flexible":true,"magnificationStep":1}`。
- `custom` 可独立使用，如 `{"custom":["1280x720"]}`。合并去重后最多 256 个尺寸。
- 每个尺寸都请求 HiDPI。`includeStandard` 默认也请求标准模式。`name` 可选，最多 128 个字符。只填名称也能导出。XML 不含 EDID，导出成功不代表系统支持所请求的模式。

- `flexible` defaults to off. Enable it to generate logical sizes at the panel aspect ratio. If `native` is `null`, supply the actual pixel dimensions, for example `"panel": "3840x2160"`.
- `minimum` and `maximum` bound logical width and height. The width increment `step` defaults to 32. The default range spans one third to the full panel width. It must fit at least two sizes.
- `magnificationStep` spaces modes by 1, 2 or 5 percentage points of magnification. Omit `step` when using this option. Example plan `{"flexible":true,"magnificationStep":1}`.
- `custom` also works alone, for example `{"custom":["1280x720"]}`. The combined list allows up to 256 unique sizes.
- Every size requests HiDPI. `includeStandard` adds standard modes by default. The optional `name` accepts up to 128 characters and works alone. The XML omits EDID. Exporting a request does not confirm macOS supports the mode.

## 合盖诊断 / Lid diagnostics

这些命令只读取本机上盖状态，不接受显示器选择器。每次调用只取一份快照。
These read-only commands take one lid snapshot per invocation and accept no display selectors.

```sh
"$MACBENTO" --cli lid
"$MACBENTO" get -lidAngle -lidClosed
```

| JSON 字段 / JSON field | 含义 / Meaning |
| --- | --- |
| `angle` | 铰链角度，单位为度 / Hinge angle in degrees |
| `closed` | 合盖判断。角度可读时以 0° 为合盖 / Lid state. When available, a 0° reading indicates a closed lid |
| `powerClosed` | 电源服务报告的原始合盖标志 / Raw lid flag reported by the power service |
| `sleepDisabled` | 电源服务报告的禁用睡眠标志 / Raw sleep-disabled flag |

缺测字段为 `null`。角度和电源合盖标志都缺失时，命令报错。若角度缺失、电源标志显示开盖且睡眠已禁用，`closed` 为 `null`。

Missing fields are `null`. The command fails if both angle and power lid flag are unavailable.
If the angle is missing, sleep is disabled and the power flag indicates an open lid, `closed` remains `null`.

`get` 按请求顺序返回逗号分隔的值。合盖为 `on`，开盖为 `off`。任一请求项未知时返回错误码 1。

`get` returns comma-separated values in request order. A closed lid returns `on` and an open lid returns `off`.
The command exits with code 1 if any requested reading is unknown.

## 查询 / Queries

兼容部分 [BetterDisplay 命令](https://betterdisplay.pro/guide/integration/cli-reference/)的 `get` 与 `set` 语法。未实现的参数会报错。
Supports a subset of the [BetterDisplay CLI](https://betterdisplay.pro/guide/integration/cli-reference/) syntax for `get` and `set`. Unsupported options return an error.

**跨应用脚本 / Cross-app scripts**

在这台单内屏 Mac 上，MacBento 0.15.0 和 BetterDisplay 5.3.3 单独查询 `-main`、`-mirror`、`-placement`、`-identifier=productName` 时结果一致。按完整或部分产品名查询也匹配同一面板。一次查询多项时，MacBento 按参数顺序返回，实测另一应用的顺序不同。脚本需要兼容两款应用时，请逐项查询。

用 `-identifier=name` 读取各应用显示的名称。两款应用的名称可不同。MacBento 还接受不带值的 `-name` 读取桌面名称。可跨应用复用的产品名仍会遇到重名设备。

On one Mac with only its internal display online, individual queries for `-main`, `-mirror`, `-placement` and `-identifier=productName` matched between MacBento 0.15.0 and BetterDisplay 5.3.3. Exact and partial product selectors matched that panel, too. MacBento returns multiple fields in argument order. BetterDisplay returned them in a different order in this test. Query one field per invocation in portable scripts.

Use `-identifier=name` for the label in each app. The labels can differ. MacBento also accepts a bare `-name` for the desktop label. Two displays can share the same product name.

`get [TARGET ...] -KEY [-KEY ...]` 接受单横线或双横线。目标须满足全部筛选条件。
Use single or double hyphens. Each matching display must satisfy all supplied selectors.

| 目标 / Target | 选择 / Selection |
| --- | --- |
| `-displayWithMainStatus` | 主屏。省略目标时默认使用主屏 / Main display, the default target |
| `-displayWithMouse` | 鼠标指针所在的桌面 / Desktop under the pointer |
| `-type=Display`, `-deviceType=Display` | 内建屏和系统判定的实体屏 / Built-in panels and displays identified as physical by macOS |
| `-type=VirtualScreen` | 系统判定的虚拟屏，含 AirPlay、随航 / Virtual displays detected by macOS, including AirPlay and Sidecar |
| `-objectType=display` | 所有屏幕记录，含虚拟屏 / All display records, including virtual screens |
| `-builtIn=on`, `-builtIn=off` | 本项目扩展，选内建或非内建屏 / Project extension selecting built-in or non-built-in screens |
| `-vendor=1552`, `-model=…`, `-serial=…` | 按十进制硬件编号匹配 / Match a nonzero decimal hardware identifier |
| `-displayWithNonMainStatus` | 其他活动桌面 / Other active desktops |
| `-displayID=3` 或 / or `-UUID=…` | 系统编号或 UUID / System ID or UUID |
| `-name="Desk Monitor"`, `-originalName=…` | 系统显示名称完全匹配 / Exact macOS display name |
| `-nameLike=desk`, `-originalNameLike=…`, `-n=desk` | 系统显示名称包含此文本，忽略大小写 / Case-insensitive substring of the macOS name |
| `-productName="Studio 27"` | 仅限 `get`，完全匹配显示器产品名 / Exact display product name, `get` only |
| `-productNameLike=studio` | 仅限 `get`，产品名包含此文本，忽略大小写 / Case-insensitive substring of the product name, `get` only |

类型未知的屏幕不匹配 `-type`。目前只筛选屏幕记录。未连接的虚拟屏定义和显示组不参与匹配。
Unknown device types do not match `-type`. Only display records are supported. Unconnected virtual definitions and display groups are excluded.

只查询活动桌面。产品名优先取自系统保存的显示器识别数据（EDID）。内屏缺少 EDID 时，读取系统的 `DisplayProductName`。优先使用美式英文，避免系统语言影响脚本。没有英文时仅接受唯一名称。
若记录校验失败、身份不符或没有产品名，产品名筛选会跳过这台屏幕。直接查询该字段会报错。
多个桌面可以同名。用 `-displayID` 或 `-UUID` 进一步筛选。

For active desktops the product name comes from display identification data (EDID). For an internal panel without EDID, MacBento uses the system’s `DisplayProductName`. It prefers US English to keep selectors stable across system languages. Without English it accepts a single unambiguous name.
Product name selectors skip displays with an invalid record, mismatched identity or missing product name. Reading that field directly returns an error in those cases.
Names can match several desktops. Add `-displayID` or `-UUID` to narrow the selection.

```sh
"$MACBENTO" get -type=Display -builtIn=off -name -displayID
"$MACBENTO" get -type=VirtualScreen -objectType=display -name
"$MACBENTO" get -vendor=1552 -model=77 -name
"$MACBENTO" get -name="Desk Monitor" -displayID -placement -main -mirror
"$MACBENTO" get -displayWithMainStatus -identifier=productName
"$MACBENTO" get -productNameLike=studio -name -displayID
"$MACBENTO" --cli read main placement main mirror
```

| 属性 / Properties | 读数 / Readings |
| --- | --- |
| `resolution`, `pixelResolution`, `hiDPI`, `refreshRate` | 逻辑尺寸、渲染尺寸、HiDPI 与刷新率 / Logical size, render size, HiDPI and refresh rate |
| `hdr`, `rotation`, `main`, `connected` | 系统状态，布尔值为 `on` 或 `off` / System state. Boolean values are `on` or `off` |
| `placement` | 桌面左上角相对主屏左上角的逻辑坐标，格式为 `XxY`，可为负数 / Logical coordinates of the desktop’s top left relative to the main display’s top left, in signed `XxY` format |
| `mirror` | 屏幕属于镜像组时为 `on`，独立时为 `off`。不区分镜像方向 / `on` for any mirror set member, `off` for an independent display. Does not indicate mirroring direction |
| `edrHeadroom`, `potentialEDRHeadroom` | 当前与理论最大余量，以标准白色为 1。只读取系统值 / Current and potential headroom relative to SDR white. Passive read only. |
| `asleep` | 在线屏幕的睡眠状态。已睡眠为 `on`，清醒为 `off`。离线时查询失败。 / Display sleep state. An online display returns `on` while asleep or `off` while awake. Offline queries fail. |
| `name`, `UUID`, `displayID`, `vendor`, `model`, `serial` | 设备标识。也可用 `get -identifier=name` / Device identifiers. Also accepts `get -identifier=name` |
| `productName` | 显示器产品名。也可用 `get -identifier=productName` / Display product name. Also accepts `get -identifier=productName` |
| `identifiers` | 逗号分隔的设备对象。`get -identifiers` 列出活动桌面和系统仍能识别的离线内建屏 / Comma-separated objects include active desktops and a missing built-in panel if macOS still identifies it |
| `colorDepth` | 当前模式每通道渲染位数，只读 / Read-only bits per rendered color channel in the current mode |
| `displayModeNumber` | 本次列表的当前模式编号，从零开始 / Zero-based index of the current mode in this list |
| `displayModeList`, `refreshRateList` | 系统公开的模式或当前尺寸的刷新率 / Available modes or rates at the current size |
| `colorProfileURL` | 当前色彩配置的文件地址 / File URL of the current color profile |
| `xdrPreset`, `xdrPresetList` | 当前参考模式名称、可用编号和名称。设备不支持时返回错误 / Active preset name and available preset IDs and names. Unsupported displays return an error |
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

用 `get -installedColorProfileURLs` 枚举系统已安装的 RGB 显示配置。每行一个文件地址。此命令不接受目标筛选。命令行不写入色彩配置或参考模式。

Use `get -installedColorProfileURLs` to list installed RGB display profiles, one file URL per line. This global query takes no selectors. Profiles and reference presets are read-only in the CLI.

这些命令影响全局设置。省略屏幕选择器。可一次查询多项。修改时只指定一项，系统确认后才返回成功。

These are system-wide settings. Omit the display selector. Query multiple fields together. Each write changes one setting and checks the result.

```sh
"$MACBENTO" get -nightShift -nightShiftValue -trueTone
```

用 `set -nightShift=on` 或 `set -trueTone=off` 写入开关。用 `toggle -nightShift` 或 `toggle -trueTone` 切换状态。用 `set -nightShiftValue=50%` 设置暖度。

Use `set -nightShift=on` or `set -trueTone=off` for explicit changes. Use `toggle -nightShift` or `toggle -trueTone` to invert a switch. Set warmth using `set -nightShiftValue=50%` or a fraction from 0 to 1.

## 设置显示模式 / Set a display mode

参照 [BetterDisplay 命令示例](https://betterdisplay.pro/guide/integration/cli-examples/)，
先用 `get -displayWithMainStatus -displayModeList` 检查主屏提供的组合。
下列命令会修改所选显示器。将示例值换成设备报告的模式。

Following the [BetterDisplay CLI reference](https://betterdisplay.pro/guide/integration/cli-reference/),
check the available combinations with `get -displayWithMainStatus -displayModeList` first.
The commands below change the selected display. Substitute values from its mode list.

```sh
"$MACBENTO" set -displayWithMainStatus -resolution=1920x1080 -hiDPI=on -refreshRate=60Hz
"$MACBENTO" set -name="Desk Monitor" -hiDPI=off
"$MACBENTO" set -displayID=3 -refreshRate=59.94
```

目标必须匹配唯一活动桌面。分辨率为逻辑尺寸。可单独指定任一项，或一次提交多项。省略的尺寸、HiDPI 和刷新率保持当前值。单独修改刷新率还会保留渲染尺寸。刷新率支持定频，精确到 0.001 Hz，支持小数点或逗号。不支持 VRR 范围和 ProMotion 名称。

Select exactly one active desktop. Resolution uses logical dimensions. Set any one option or combine them in a single change. Omitted dimensions, HiDPI and refresh rate retain their current values. A rate-only change also preserves render dimensions. Fixed rates accept a decimal point or comma with up to three decimal places in Hz. VRR ranges and ProMotion labels are unsupported.

命令不选择近似值。无法唯一匹配时不写入。系统读回与目标一致才返回 `{"confirmed":true}`。读回不符时，命令核对目标身份后尝试恢复并复查原模式。若设备已更换，不再写入。命令行不显示倒计时确认窗。读回确认只核对系统报告，无法验证面板画面。

The command requires a unique exact match. It returns `{"confirmed":true}` only after the system reports the requested mode. A mismatch triggers an identity check, a rollback attempt if needed and a second read. A replacement display receives no further writes. The CLI has no timed confirmation dialog. Readback verifies the system report and cannot verify the visible image.

`get -colorDepth` 只查当前模式。`get -displayModeList -json` 为每个可核实的档位列出 `colorDepth`、`native` 和 `default`。位数缺失或同档冲突时省略 `colorDepth`。单查未知位深返回失败。外屏实际收到的信号需在“传输色彩”另查。

`get -colorDepth` reads the current mode. `get -displayModeList -json` includes `colorDepth`, `native` and `default` when available. Missing or conflicting depths omit the field. A single depth read fails if unknown. Inspect external link formats separately in 传输色彩.

主屏文本请求只查尺寸、密度、刷新率、模式编号或列表时跳过窗口系统的屏幕名称读取。模式编号、模式列表与刷新率列表共用一次枚举。JSON 保留完整的屏幕身份和名称。

Main-display text queries limited to dimensions, density, rate, mode index or lists skip window system name lookup. The mode index, mode list and refresh rate list share a single enumeration. JSON retains full display identity and name.

用 `get -displayWithMainStatus -displayModeNumber` 获取当前编号。也可在 JSON 中读取整数编号。用 `set -UUID=… -displayModeNumber=N` 单独切换。将 N 换成本次 MacBento 列表中的编号。不要混用尺寸、刷新率或密度参数。编号不跨设备或重连保存。每次先查列表，命令会在写入前再次核对目标行。换屏或重新连接后，旧编号会指向不同模式。

Use `get -displayWithMainStatus -displayModeNumber` for the current index. JSON reports it as an integer. To switch, replace N in `set -UUID=… -displayModeNumber=N` with an index from the current MacBento list. This option takes no size, rate or density flags. Query again after any reconnection. Indices can change between invocations. The command checks the selected row again just before writing.

## HDR 与旋转 / HDR and rotation

`set -UUID=… -hdr=on` 或 `-hdr=off` 仅用于支持开关 HDR 的显示器。`set -UUID=… -rotation=90` 可选择 0、90、180 或 270 度。加上 `-offset` 可增加或减少 90、180 或 270 度。角度不接受 `-min` 或 `-max`。一次只改一项，目标须清醒且不在镜像组。

Use `set -UUID=… -hdr=on` or `-hdr=off` on a display with a writable HDR switch. Set 0, 90, 180 or 270 degrees with `set -UUID=… -rotation=90`. Add `-offset` to apply a positive or negative 90, 180 or 270 degree turn. Angles reject `-min` and `-max`. Change one setting at a time on an awake, unmirrored display.

切换立即生效。已是目标值时只复核读数。实际写入后连续两次读到目标值才返回 `{"confirmed":true}`。超时或取消时，仅在身份和读数仍可确认且没有其他改值时尝试恢复原值。换屏或读数冲突时停止。请在系统设置中核实画面。

Changes take effect immediately. A matching value needs no write. After a write, two consecutive matches are required for `{"confirmed":true}`. A timeout or cancellation triggers a restoration attempt only when the original screen and a known value can be verified. Screen replacement or a conflicting reading stops further writes. Check the picture in System Settings.

## 硬件写入 / Hardware writes

写入前须选中唯一屏幕。一次只写一个值。
Select exactly one screen. Each invocation writes one setting.

- `--cli set DISPLAY brightness|contrast|volume INTEGER` 使用整数 0–100。Use integer percentages from 0 to 100.
- `--cli set DISPLAY input CODE` 使用十进制编号 1–255。Use a decimal input code from 1 to 255.
- `set TARGET -hardwareBrightness=0.8` 也可写 `-hardwareBrightness=80%` 或 `-hardwareBrightness -value=0.8`。Use a fraction or a percentage for any hardware level listed above.
- `set TARGET -autoBrightness=on` 改变受支持苹果屏的自动亮度。Use `on` or `off` to control automatic brightness on a supported Apple display.
- `set TARGET -mute=on` 与 `-mute=off` 控制静音。Use `on` or `off` for mute.
- `set TARGET -changeInputSource=CODE` 切换信号源，会中断当前画面。Changing inputs interrupts the current picture.

### 量程与偏移 / Scale and offsets

连续硬件控制默认使用 0–1。带数字的 `-min` 和 `-max` 改变读写单位。带百分号的值始终按完整量程计算。开关和输入源不接受这些参数。

Continuous hardware controls default to 0–1. Numeric `-min` and `-max` set the units for reads and writes. Percentages refer to the full span. Switches and input codes reject range modifiers.

| 示例 / Example | 行为 / Behavior |
| --- | --- |
| `get -brightness -min=0 -max=100` | 按 0–100 输出当前亮度 / Return current brightness on a 0–100 scale |
| `get -brightness -value -min -max` | 按当前值、下限、上限输出。省略 `-value` 仅输出上下限 / Return current value, minimum and maximum. Omit `-value` to return just the limits |
| `set TARGET -volume=60 -min=10 -max=110` | 设置为 50% / Set volume to 50% |
| `set TARGET -offset -brightness=-10%` | 从当前亮度减去 10 个百分点 / Decrease brightness by ten percentage points |
| `set TARGET -offset -volume=5 -min=10 -max=110` | 按跨度 100 增加五个百分点 / Raise volume by five percentage points on a 100-unit span |

偏移量不得超过一个完整量程。应用先读取当前值，核对屏幕身份后再写入。结果限制在设备量程内。多个进程同时写入时，偏移操作不保证原子性。

An offset cannot exceed the full span. The app reads the current level and rechecks the display identity before writing. The result is clamped to the hardware range. Concurrent processes can interleave these operations.

`submitted` 表示硬件指令发送成功。再次读取以核实。硬件设置和模式设置分开执行。任意 DDC 写入及恢复出厂设置均未开放。
A successful hardware submission needs readback for confirmation. Issue hardware and display mode commands separately. Arbitrary DDC writes and factory resets are unavailable.

## 本地 MCP / Local MCP

以 `--mcp` 启动标准输入输出服务。提供五个只读工具。`list_displays` 和 `get_main_mode` 不接受参数。`list_modes`、`get_hardware`、`get_edid` 需要字符串参数 `display`。只向可信客户端提供 EDID。

Launch with `--mcp` over standard input and output. All five tools are read-only. `list_displays` and `get_main_mode` accept no arguments. The other three require a string `display` argument. Share EDID only with trusted clients.

在同一会话反复调用 `get_main_mode`，可省去每次启动进程的时间。每次直接读主屏当前模式，不枚举屏幕。一次性命令 `--cli main-mode` 返回相同内容。两者都返回 `mode`（桌面宽高、像素宽高与毫赫兹）、`hiDPI` 和已知的 `colorDepth`。不含屏幕身份。

Reuse `get_main_mode` in a single session to avoid launching a process per read. Each call reads the current main mode without listing screens. The one-shot command `--cli main-mode` returns the same JSON. Both include `mode` (logical and pixel dimensions and millihertz), `hiDPI` and `colorDepth` when known. Neither includes display identity.
