# 性能对比 / Performance comparison

在同一台 Mac 上读取两款应用的主进程。脚本不启动或退出应用，不修改设置。使用 Xcode 或命令行工具自带的 Swift。

Measure both main processes on the same Mac. The script leaves applications and settings unchanged. Use Swift from Xcode or Command Line Tools.

```sh
swift Benchmarks/compare.swift 60
```

若同时打开了多份 MacBento，用 `MACBENTO_APP` 指定被测程序包。默认按可执行文件名匹配。查询脚本默认使用 `dist/MacBento.app`。

Use `MACBENTO_APP` to select a particular app bundle when multiple copies are running. Process sampling defaults to executable name matching. The query script defaults to `dist/MacBento.app`.

```sh
MACBENTO_APP=dist/universal/MacBento.app swift Benchmarks/compare.swift 60
MACBENTO_APP=dist/universal/MacBento.app swift Benchmarks/resolution.swift
```

比较 MacBento 两个版本时，指定两个不同的程序包路径。两份程序都应处于相同的窗口状态，且应隔离自动化设置。脚本只读已运行的进程。

To compare MacBento versions, specify two distinct bundle paths. Match window visibility and isolate automation settings. The script only reads existing processes.

```sh
MACBENTO_APP=dist/0.9.0/MacBento.app MACBENTO_BASELINE=dist/0.8.0/MacBento.app swift Benchmarks/compare.swift 20
```

## 复现步骤 / Reproduction

1. 使用发布版。记录系统、芯片、两款应用的版本和当前提交。
2. 确认每款应用只运行一份。使用同一套显示器和分辨率。
3. 先关闭设置窗口、停止串流。保持菜单栏空闲 30 秒后采样。
4. 单独测窗口可见场景。让两个窗口都可见，展示相同内容。记录焦点和后台刷新差异。
5. 每个场景至少重复三轮。报告每项读数的中位数和范围。列出未对齐的功能。

1. Use release builds. Record macOS, chip, app versions and commit.
2. Run one copy of each app. Keep the display setup and resolutions fixed.
3. Close settings windows and stop streams. Let both menu bar apps idle for 30 seconds before sampling.
4. Separately measure visible windows with equivalent content. Record focus and background refresh differences.
5. Repeat each workload at least three times. Report the median and range of each metric. Document feature gaps.

## 读数 / Metrics

| 指标 / Metric | 中文 | English |
|---|---|---|
| CPU | 用户态与系统态 CPU 时间增量除以实际经过时间。一个满载核心计为 100%。 | User and system CPU time deltas divided by elapsed time. One saturated core is 100%. |
| RSS | 进程的驻留内存，含共享页。 | Resident memory includes shared pages. |
| Physical footprint | 内核记在进程名下的内存。与 RSS 分开报告。 | Memory charged to the process by macOS. Reported separately from RSS. |
| Wakeups | 中断唤醒和处理器退出空闲分别按秒计。两者不能相加。 | Interrupt and package idle wakeups per second. The counters overlap. |
| Disk I/O | 采样期内系统记账的磁盘读写增量。 | Changes in OS disk read and write counters over the interval. |

默认 30 秒，范围 1 到 3600 秒。每秒读取一次，含开始和结束。内存报告所有样本的算术平均值和最大值。短时峰值会漏采。若进程不唯一、进程退出或读数不可用，对应列为 `N/A`。两列完整返回 0，数据不完整返回 1，参数错误返回 2。

The default is 30 seconds, with a range of 1–3600 seconds. Sampling occurs once per second, including both endpoints. Memory figures are the arithmetic mean and maximum of samples. Short spikes can be missed. A missing, duplicate, terminated or unreadable process yields `N/A`. Exit codes are 0 for complete results, 1 for incomplete data and 2 for invalid arguments.

主进程数据不包含辅助进程、窗口服务器和额外 GPU 开销。它不能证明启动更快、操作延迟更低、耗电更少或整体性能更好。两款应用同时运行会竞争资源。请限定结论适用的场景。

The measurements exclude helper processes, WindowServer and additional GPU costs. They cannot establish startup time, interaction latency, energy savings or overall superiority. Both apps compete for resources during a run. Limit claims to the measured workload.

## 分辨率查询耗时 / Resolution query latency

在项目根目录执行。默认对照已运行的 BetterDisplay，需启用其命令行查询。如需对比两个 MacBento 版本，用 `MACBENTO_BASELINE` 指定另一份程序包。MacBento 命令行查询无需启动图形界面。多屏时加 `--main-display`。

Run from the repository root. The default reference is a running BetterDisplay with CLI queries enabled. To compare two MacBento versions, set `MACBENTO_BASELINE` to a separate app bundle. MacBento CLI queries do not require a running GUI. With multiple displays, use `--main-display`.

```sh
swift Benchmarks/resolution.swift
MACBENTO_APP=dist/0.29.0/MacBento.app swift Benchmarks/resolution.swift --main-display
MACBENTO_APP=dist/0.29.0/MacBento.app MACBENTO_BASELINE=dist/0.28.0/MacBento.app swift Benchmarks/resolution.swift --main-display
```

默认两边均执行 `get -resolution`。指定主屏时，两边均执行 `get -displayWithMainStatus -resolution`。两种查询分开比较。每轮交替先后顺序，每款先预热两次，再各测 20 次。计时包含创建进程、读取输出和等待退出。输出须与系统逻辑尺寸一致。若前后屏幕数、主屏编号或主屏分辨率不同，本轮作废。

Both executables receive `get -resolution` by default or `get -displayWithMainStatus -resolution` in explicit main-display mode. Keep the two workloads separate. Order alternates each round. Two warm-ups precede 20 timed runs per app. Each time includes process launch, output collection and exit. Both results must match the logical resolution. The script discards a run if the display count, primary display ID or primary resolution differs at the end.

用 `MACBENTO_APP=dist/0.29.0/MacBento.app swift Benchmarks/resolution.swift --json` 测量同一版的两种主屏查询。先取消 `MACBENTO_BASELINE`。此模式只启动指定的 MacBento。计时后另行核对 JSON 中的编号、状态、属性和尺寸。

Run the command above with `--json` and no `MACBENTO_BASELINE` to compare a JSON request with a text query in the same MacBento build. Only MacBento is invoked. Checks for display ID, status, property and dimensions run after timing.

指定两个支持结构化查询的 MacBento 版本，分别执行相同的 JSON 请求。预热和实测的完整输出都须逐字节相同。核对放在计时结束后。

Supply two JSON-capable MacBento builds to time identical structured requests. After timing, the script checks every reply, including warm-ups, against the first response byte for byte.

```sh
MACBENTO_APP=dist/0.29.0/MacBento.app MACBENTO_BASELINE=dist/0.28.0/MacBento.app swift Benchmarks/resolution.swift --json
```

设置两个 MacBento 路径后，用 `--mode-list` 比较主屏模式列表。计时后验证编号连续、包含主屏尺寸，且每次返回的完整列表逐字节相同。

Set both MacBento paths and use `--mode-list` to compare primary display mode lists. After timing, verify consecutive indices, presence of the current desktop size and byte-identical complete lists for every call.

```sh
MACBENTO_APP=dist/0.29.0/MacBento.app MACBENTO_BASELINE=dist/0.28.0/MacBento.app swift Benchmarks/resolution.swift --mode-list
```

## 主屏快照 / Main mode snapshot

`MACBENTO_APP=dist/0.29.0/MacBento.app swift Benchmarks/snapshot.swift` 对照同一程序的两种读取方式。脚本单列启动会话与首次读取的耗时。之后交替调用 `--cli main-mode` 和 `get_main_mode`，各预热两次，计时 20 次。逐次核对请求编号和完整快照。主屏或输出变化即中止。会话只在脚本运行时存在。

Compare two entry points in one build. The probe reports MCP startup with initialization and the first read separately. It alternates one-shot CLI launches and calls over the open local session, with two warm-ups and 20 timed calls each. It checks request IDs and byte-identical snapshots, stops on a changed display or payload and closes the session on exit.

## 显示模式搜索 / Display mode search

只编入正式筛选器与依赖。以 64 个桌面尺寸、两种密度和五档刷新率生成 640 个模式。预热一次后，按空查询、桌面尺寸、密度、比例与刷新率组合、放大率与密度组合、无匹配的顺序执行 100 轮。每次核对返回模式和顺序。内存只统计测量进程。测量不包含设备枚举、表格绘制和真实按键。

The probe uses 64 sizes, two densities and five refresh rates for 640 modes. After one warm-up it repeats six queries 100 times. They cover empty input, dimensions, density, aspect plus refresh rate, magnification plus density, and a miss. Each query verifies values and order. The probe measures its own footprint and excludes display enumeration, table rendering and keystrokes.

```sh
tmp=$(mktemp -d)
a=Sources/MacBento
swiftc -O -whole-module-optimization -parse-as-library \
  "$a"/Displays/{DisplayMode,DisplayCatalog,ScalePresentation,ScaleLimits,ModeInspection,ModeFilter}.swift \
  "$a/Activity/ProcessMeter.swift" Benchmarks/modes.swift -o "$tmp/after"
git archive 82d7ccc Sources/MacBento/{Activity,Displays,Interface} | tar -xf - -C "$tmp"
a="$tmp/Sources/MacBento"
{ echo 'import Foundation'; sed -n '/^struct ModeFilter: /,/^}/p' "$a/Interface/ModeBrowser.swift"; } > "$tmp/filter.swift"
swiftc -O -whole-module-optimization -parse-as-library \
  "$a"/Displays/{DisplayMode,DisplayCatalog,ScalePresentation,ScaleLimits}.swift \
  "$tmp/filter.swift" "$a/Activity/ProcessMeter.swift" Benchmarks/modes.swift -o "$tmp/before"
for k in before after after before before after; do echo "$k"; "$tmp/$k"; done
```

2026-12-13 · Apple M4 · macOS 27.0 · 每组 600 次 / 600 queries per run

| 筛选器 / Filter | 三组单次均值 / Mean ms per query | 三组结束时的记账内存 / Final footprint (MiB) |
|---|---:|---:|
| 0.26.0 | 0.898 / 0.796 / 0.805 | 3.407 / 3.313 / 3.313 |
| 0.27.0 | 0.472 / 0.477 / 0.478 | 3.251 / 3.251 / 3.251 |

## 搜索框解析 / Search field parsing

```sh
tmp=$(mktemp -d)
src=Sources/MacBento/Launcher
swiftc -O -whole-module-optimization -enable-bare-slash-regex -parse-as-library \
  Sources/MacBento/Activity/ProcessMeter.swift Benchmarks/launcher.swift \
  "$src/QuickCalculation.swift" "$src/UnitConversion.swift" "$src/TimeConversion.swift" -o "$tmp/launcher"
for batch in search calculate time; do "$tmp/launcher" "$batch"; done
```

每个场景用独立进程。四个输入轮换一万次，每次核对返回值。列依次为场景、次数、平均微秒、前四次和一万次后的系统记账内存增量（KiB）。增量相对首次调用前。普通搜索只检查计算器能否让出搜索词。时间场景只测带时区的日期转时间戳。测试不读应用列表、界面或剪贴板。

Each scenario starts a fresh process. Four inputs rotate over 10,000 calls. Each result is checked. Columns give the scenario, call count, mean microseconds per call and footprint deltas in KiB after four and 10,000 calls, relative to the start. Search measures the calculator declining ordinary input. Time measures dates with explicit offsets converted to timestamps. The app index, UI and clipboard are excluded.

## 进程列表测量 / Process list benchmark

```sh
swiftc -O -whole-module-optimization -parse-as-library Sources/MacBento/Activity/ProcessMeter.swift Benchmarks/process.swift -o /tmp/macbento-process
for sample in stable missing churn replace spike; do /tmp/macbento-process "$sample"; done
```

每个场景用 760 个模拟编号，连续采样 3000 帧。依次测试编号固定、四分之一不可读、每 50 个替换一个、全部替换、数量在 760 和 152 之间交替。只读基准进程自身的内存。比较两版时沿用同一脚本，每次启动新进程。

Each case runs 3,000 frames with 760 synthetic IDs. Cases keep the IDs fixed, fail one in four reads, swap one ID in every 50, replace all IDs, or alternate between 760 and 152 IDs. Only the probe’s own memory is read. Use the same probe and a fresh process for each build and case.

输出依次为场景、总行数、抽查校验和、每行字节数、每帧平均微秒、抽样最大记账内存增量和末次增量。后两列按字节计。先核对总行数和校验和。内存抽样覆盖前十帧、之后每 200 帧及末次。短时峰值会漏采。

Columns give the case, total rows, sample checksum, bytes per row, mean microseconds per frame, largest sampled footprint increase and final increase. Both increases are in bytes. Compare row counts and checksums first. Memory samples cover the first ten frames, every 200 frames and the end. Short peaks can be missed.

## 进程详情测量 / Process detail benchmark

0.21.0 · Apple M4 · macOS 27.0

每轮启动一个独立进程。给它和它启动的管道子进程各建一行。反复读取父进程，验证线程数、运行时长、父子编号和子进程名称。末次采样后反查子进程的父进程，再确认错误的启动时刻不能复用编号。管道关闭后回收子进程。

Each run creates a fresh process with two rows representing itself and its pipe reader. Each parent sample verifies thread count, uptime, family IDs and child name. After the last measurement, the probe checks the reverse link and rejects a mismatched start timestamp. Closing the pipe releases the child.

| 读取次数 / Reads | 1 · MiB | 2 · MiB | 3 · MiB |
|---:|---:|---:|---:|
| 0 | 2.079 | 2.079 | 2.079 |
| 100 | 2.141 | 2.141 | 2.141 |
| 1,000 | 2.141 | 2.141 | 2.141 |
| 10,000 | 2.172 | 2.157 | 2.157 |

三轮校验均通过。表中是基准进程的记账内存。每轮一万次读取后，增量中位数为 0.078 MiB。测试未加载界面或进程列表。无法据此判断整款应用长期运行的内存变化。

All three runs passed. The table shows the probe’s physical footprint. The median increase after 10,000 detail reads was 0.078 MiB. This excludes the UI and list sampler. Long-term application memory usage remains unmeasured.

```sh
tmp=$(mktemp -d)
a=Sources/MacBento/Activity
swiftc -O -parse-as-library "$a/ProcessMeter.swift" "$a/ProcessDetail.swift" Benchmarks/detail.swift -o "$tmp/detail"
for n in 1 2 3; do "$tmp/detail" || break; done
```

## 图片取色测量 / Image palette benchmark

0.20.0 · Apple M4 · macOS 27.0

用 `Packaging/Arrangement.png` 的独立副本测试读取、解码和提取五种主色。每次启动独立进程，分别处理 1 张或连续 20 张。每张都核对预览尺寸为 1316 × 1436、中心像素可读、主色一致。每组测三次。表中为中位数。

The probe reads independent copies of `Packaging/Arrangement.png`, decodes each preview and extracts five dominant colors. Each fresh process samples one file or twenty in sequence. It verifies the 1316 × 1436 preview, center pixel and matching colors. Cells show medians of three runs.

| 张数 / Files | 开始前 / Before MiB | 进程峰值 / Peak MiB | 结束后 / After MiB | 耗时 / Total ms |
|---:|---:|---:|---:|---:|
| 1 | 2.094 | 25.938 | 11.594 | 33.31 |
| 20 | 2.250 | 34.454 | 12.720 | 396.13 |

耗时从读取图片算起，包含校验。记账内存峰值含进程启动和准备文件。结束后等 500 毫秒再读内存。两组都高于初始值。测试不含界面，也未测长期空闲。

Timing starts with image loading and includes validation. Peak physical footprint includes process startup and file preparation. Final readings taken after 500 ms remained above baseline in both groups. This excludes the UI and long-term idle behavior.

```sh
tmp=$(mktemp -d)
a=Sources/MacBento
swiftc -O -parse-as-library "$a/Capture/PinnedImage.swift" "$a/Images/ImageExport.swift" "$a/Images/ImageExportBatch.swift" \
  "$a/Pixel/PixelColor.swift" "$a/Pixel/ImagePalette.swift" Benchmarks/images.swift -o "$tmp/images"
for n in 1 20 20 1 1 20; do "$tmp/images" "$n" --palette || break; done
```

## MacBento 0.29.0 渲染位深、主屏快照、进程趋势、窗口微调和裁剪 / Render depth, main mode snapshots, process trends, window steps and cropping

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.29.0 (`e5fabad`) · MacBento 0.28.0 (`6f4b2d0`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

基准脚本使用 `--main-display`，对两款应用执行 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 27.63 和 84.12 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, all 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 27.63 and 84.12 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.29.0 | 27.50 / 33.85 | 27.63 / 33.34 | 29.42 / 33.44 |
| BetterDisplay 5.3.3 | 83.86 / 91.63 | 88.03 / 93.77 | 84.12 / 96.95 |

**单次命令的资源峰值 / Per-command resource use**

另用 `/usr/bin/time -l` 运行相同查询。每轮交替执行，双方各预热两次，再各测 20 次。每格按顺序列出三轮中位数。计数只覆盖新启动的查询进程。已运行的应用和其他服务消耗的资源未计入。

A separate run prefixed the same query with `/usr/bin/time -l`. Each round alternated the tools and included two warm-ups and 20 measured calls per tool. Each cell lists the three round medians in order. Only the new command process is measured. Work done in existing applications and services is excluded.

| 指标 / Metric | MacBento 0.29.0 | BetterDisplay 5.3.3 |
|---|---:|---:|
| 记账内存峰值 / Peak footprint (MiB) | 2.860 / 2.860 / 2.860 | 12.782 / 12.782 / 12.774 |
| 驻留内存峰值 / Maximum RSS (MiB) | 12.016 / 12.016 / 12.016 | 45.781 / 45.766 / 45.766 |
| 完成的指令 / Instructions retired (millions) | 90.562 / 90.581 / 90.536 | 470.171 / 469.416 / 469.613 |
| 处理器周期 / Cycles elapsed (millions) | 31.065 / 30.996 / 31.277 | 172.258 / 171.141 / 171.787 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.29.0 | MacBento 0.28.0 |
|---|---:|---:|
| CPU (%) | 0.000 (0.000–0.001) | 0.000 (0.000–0.001) |
| 系统记账内存 / Physical footprint (MiB) | 13.657 (13.657–13.676) | 13.610 (13.610–13.624) |
| 驻留内存 / RSS (MiB) | 67.703 (67.703–67.721) | 67.625 (65.870–67.625) |
| 中断唤醒 / Interrupt wakeups per second | 0.000 (0.000–0.100) | 0.000 (0.000–0.050) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

未打开菜单、声音或活动监控。系统记账内存中位数比上版高 0.047 MiB。驻留内存高 0.078 MiB。短时测量不代表长期表现。通用压缩包为 7,517,085 字节，增加 62,319 字节。

The menu, Sound and Activity stayed closed. Median physical footprint was 0.047 MiB higher. Median RSS was 0.078 MiB higher. Short runs do not establish long-term behavior. The universal archive grew by 62,319 bytes to 7,517,085 bytes.

**活动监控开关十轮 / Ten Activity visibility cycles**

单独运行一次 `activity.swift`，每轮读取 524 至 527 个进程。十次隐藏后，快照和两条趋势均已清空。首次使用前记账内存为 1.938 MiB，末轮隐藏两秒后为 2.719 MiB。测试包括分配器与运行时，不含界面、排序或进程详情。

One standalone run of `activity.swift` read 524–527 processes per cycle. All ten hides cleared the snapshot and both histories. Physical footprint was 1.938 MiB before first use and 2.719 MiB two seconds after the final hide. The probe includes allocator and runtime overhead and excludes UI, sorting and process details.

**主屏快照 / Main mode snapshot**

同一通用包运行三轮。每轮新建本地 MCP 会话。建连与首次读取单列。接着按交替顺序各预热两次，再各计时 20 次。单次命令计入进程启动和退出。会话内调用计入管道往返与协议解析。每次的模式 JSON 原文一致。下表单位为毫秒。三轮中位数的中位数为单次命令 31.942 毫秒，已预热的会话 0.229 毫秒。

Each of three rounds opened a new local MCP session using the same universal build. Setup and the first read are separate. After two warm-ups per path, the probe alternated 20 timed calls each. CLI times include launch and exit. Session calls include the pipe round trip and protocol parsing. Every mode payload matched byte for byte. The medians of round medians were 31.942 ms for one-shot CLI and 0.229 ms for warm session reads. All values below are milliseconds.

| 轮次 / Round | 建连 / Setup | 首次读取 / First read | CLI · median / P95 | MCP · median / P95 |
|---|---:|---:|---:|---:|
| 1 | 17.527 | 20.253 | 31.942 / 34.292 | 0.217 / 4.152 |
| 2 | 10.879 | 19.964 | 30.113 / 33.575 | 0.229 / 0.277 |
| 3 | 10.038 | 22.581 | 32.462 / 33.316 | 0.243 / 0.284 |

**主屏模式列表 / Primary mode list**

两版均以 `--mode-list` 测量文本命令 `get -displayWithMainStatus -displayModeList`。每轮交替先后次序，各预热两次，计时 20 次。三轮共 132 次输出逐字节相同。所有编号连续，包含当前桌面尺寸。两版都跳过窗口与屏幕名称读取。两版各轮中位数的中位数分别为 32.09 和 32.10 毫秒。表中单位为毫秒。

Both builds used `--mode-list` for the text command above. Each round alternated the order and included two warm-ups and 20 timed calls per version. All 132 lists matched byte for byte with consecutive indices and the current desktop size present. Both versions skip window and screen name lookup. The medians of the round medians were 32.09 and 32.10 ms respectively. Times below are in milliseconds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.29.0 | 32.09 / 34.32 | 29.74 / 33.46 | 32.99 / 35.95 |
| MacBento 0.28.0 | 32.10 / 33.83 | 30.11 / 33.55 | 33.23 / 34.98 |

**同版结构化与文本查询 / JSON and text in one build**

用 `--json` 对比同一版 MacBento。两种写法都只请求主屏尺寸。JSON 还核对并返回屏幕身份与逐项状态。读数含启动、查询、编码、输出和退出，不含测试脚本解析结果的时间。单位为毫秒。每轮各测 20 次。

With `--json`, both commands request only the main display resolution. The JSON path also resolves the display identity and includes per-field status. Timings cover launch, lookup, encoding, output and exit. Validation in the benchmark is outside the timer. Each round measures 20 calls per format in milliseconds.

| 入口 / Format | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| JSON | 50.97 / 63.09 | 54.41 / 64.84 | 53.59 / 58.55 |
| 文本 / Text | 28.03 / 35.45 | 32.88 / 35.61 | 29.72 / 34.38 |

**两版 JSON 查询 / JSON across builds**

同一块内屏上交替启动两个版本。每轮各预热 2 次、计时 20 次。每组三轮共 132 份响应逐字节相同。下表单位为毫秒。这次只测单屏。双屏另用临时虚拟屏核对主屏模式列表，跳过副屏的查询与完整枚举结果一致。双屏测试只验证结果。

Both builds alternated on one internal panel. In each set of three rounds, all 132 responses matched byte for byte, including two warm-ups and 20 timed calls per build per round. Values are in milliseconds. A separate correctness test with a temporary virtual display confirmed that the main display mode list matched full enumeration. That test did not time multiple displays.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.29.0 JSON | 51.01 / 58.39 | 50.57 / 59.17 | 52.53 / 59.66 |
| MacBento 0.28.0 JSON | 44.61 / 49.59 | 47.26 / 50.61 | 45.56 / 49.31 |

首组各轮中位数的中位数为 0.29 版 51.01 毫秒，0.28 版 45.56 毫秒。交换程序包参数位置再测三轮，得到下表。第二组的中位数分别为 50.10 与 44.95 毫秒。

The initial medians of round medians were 51.01 ms on 0.29 and 45.56 ms on 0.28. We swapped the bundle arguments for three more rounds, shown below. The second set gave 50.10 and 44.95 ms respectively.

| 交换参数 / Reversed arguments | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.29.0 JSON | 51.01 / 61.72 | 50.10 / 57.62 | 49.25 / 56.20 |
| MacBento 0.28.0 JSON | 44.07 / 50.33 | 47.48 / 51.43 | 44.95 / 51.38 |

**更换副本位置复测 / Repeat with fresh copies**

原目录的两组 JSON 测试中，新版分别慢 5.45 和 5.15 毫秒。用 `ditto` 将两版分别复制到同一临时目录的版本子目录。核对文件一致并验证签名。系统临时目录中的两份副本均出现沙盒权限警告，因此该组只核对输出，未计入下表。随后在工作区 `.build/verification` 下换用新副本，未出现警告。三轮各 20 次计时，另各预热两次。全部 132 份响应逐字节相同。两版中位数为 45.94 和 46.23 毫秒。两种路径下的差异不一致，尚未确定原因。

The new build took 5.45 and 5.15 ms longer in the original paths. We used `ditto` to copy both builds into sibling version directories, verified identical files and checked the signatures. Both copies under the system temporary directory produced sandbox warnings, so we excluded their times. Fresh copies under `.build/verification` ran without warnings. Each of three rounds used two warm-ups and 20 timed calls per build. All 132 responses matched. The medians of the round medians were 45.94 and 46.23 ms. The gap differed between locations. Its cause is unresolved.

| 工作区副本 / Fresh copies | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.29.0 JSON | 45.94 / 49.02 | 46.79 / 51.96 | 45.71 / 51.14 |
| MacBento 0.28.0 JSON | 45.70 / 49.66 | 46.23 / 50.80 | 48.35 / 50.90 |

## MacBento 0.28.0 模式编号、屏幕对齐、图文标注与常用颜色 / Mode indices, display alignment, labels and swatches

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.28.0 (`6f4b2d0`) · MacBento 0.27.0 (`0a2458d`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

基准脚本使用 `--main-display`，对两款应用执行 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 29.67 和 87.00 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, all 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 29.67 and 87.00 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.28.0 | 30.16 / 33.82 | 29.67 / 37.70 | 28.55 / 33.18 |
| BetterDisplay 5.3.3 | 87.00 / 97.51 | 87.39 / 97.52 | 86.21 / 98.82 |

**单次命令的资源峰值 / Per-command resource use**

另用 `/usr/bin/time -l` 运行相同查询。每轮交替执行，双方各预热两次，再各测 20 次。每格按顺序列出三轮中位数。计数只覆盖新启动的查询进程。已运行的应用和其他服务消耗的资源未计入。

A separate run prefixed the same query with `/usr/bin/time -l`. Each round alternated the tools and included two warm-ups and 20 measured calls per tool. Each cell lists the three round medians in order. Only the new command process is measured. Work done in existing applications and services is excluded.

| 指标 / Metric | MacBento 0.28.0 | BetterDisplay 5.3.3 |
|---|---:|---:|
| 记账内存峰值 / Peak footprint (MiB) | 2.797 / 2.797 / 2.797 | 12.751 / 12.782 / 12.782 |
| 驻留内存峰值 / Maximum RSS (MiB) | 11.953 / 11.953 / 11.953 | 45.750 / 45.797 / 45.813 |
| 完成的指令 / Instructions retired (millions) | 90.293 / 90.325 / 90.306 | 467.605 / 468.654 / 468.782 |
| 处理器周期 / Cycles elapsed (millions) | 30.746 / 31.196 / 31.083 | 171.270 / 172.677 / 172.862 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.28.0 | MacBento 0.27.0 |
|---|---:|---:|
| CPU (%) | 0.000 (0.000–0.001) | 0.000 (0.000–0.001) |
| 系统记账内存 / Physical footprint (MiB) | 13.563 (13.563–13.569) | 13.704 (13.704–13.709) |
| 驻留内存 / RSS (MiB) | 64.109 (64.080–65.449) | 64.312 (64.312–65.594) |
| 中断唤醒 / Interrupt wakeups per second | 0.000 (0.000–0.100) | 0.000 (0.000–0.100) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

未打开菜单、声音或活动监控。系统记账内存中位数比上版低 0.141 MiB。驻留内存低 0.203 MiB。短时测量不代表长期表现。通用压缩包为 7,454,766 字节，增加 186,322 字节。

The menu, Sound and Activity stayed closed. Median physical footprint was 0.141 MiB lower. Median RSS was 0.203 MiB lower. Short runs do not establish long-term behavior. The universal archive grew by 186,322 bytes to 7,454,766 bytes.

**活动监控开关十轮 / Ten Activity visibility cycles**

单独运行一次 `activity.swift`，每轮读取 523 至 535 个进程。十次隐藏后，快照和两条趋势均已清空。首次使用前记账内存为 1.954 MiB，末轮隐藏两秒后为 2.751 MiB。测试包括分配器与运行时，不含界面、排序或进程详情。

One standalone run of `activity.swift` read 523–535 processes per cycle. All ten hides cleared the snapshot and both histories. Physical footprint was 1.954 MiB before first use and 2.751 MiB two seconds after the final hide. The probe includes allocator and runtime overhead and excludes UI, sorting and process details.

**主屏模式列表 / Primary mode list**

两版均以 `--mode-list` 测量文本命令 `get -displayWithMainStatus -displayModeList`。每轮交替先后次序，各预热两次，计时 20 次。三轮共 132 次输出逐字节相同。所有编号连续，包含当前桌面尺寸。0.28 跳过窗口与屏幕名称读取。两版各轮中位数的中位数分别为 30.82 和 48.82 毫秒。表中单位为毫秒。

Both builds used `--mode-list` for the text command above. Each round alternated the order and included two warm-ups and 20 timed calls per version. All 132 lists matched byte for byte with consecutive indices and the current desktop size present. Version 0.28 skips window and screen name lookup. The medians of the round medians were 30.82 and 48.82 ms respectively. Times below are in milliseconds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.28.0 | 31.87 / 35.22 | 30.82 / 32.52 | 30.62 / 41.85 |
| MacBento 0.27.0 | 48.18 / 54.84 | 48.92 / 59.43 | 48.82 / 60.66 |

**同版结构化与文本查询 / JSON and text in one build**

用 `--json` 对比同一版 MacBento。两种写法都只请求主屏尺寸。JSON 还核对并返回屏幕身份与逐项状态。读数含启动、查询、编码、输出和退出，不含测试脚本解析结果的时间。单位为毫秒。每轮各测 20 次。

With `--json`, both commands request only the main display resolution. The JSON path also resolves the display identity and includes per-field status. Timings cover launch, lookup, encoding, output and exit. Validation in the benchmark is outside the timer. Each round measures 20 calls per format in milliseconds.

| 入口 / Format | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| JSON | 53.78 / 59.86 | 53.60 / 57.93 | 52.48 / 60.22 |
| 文本 / Text | 33.56 / 35.26 | 29.09 / 32.86 | 33.39 / 35.56 |

**两版 JSON 查询 / JSON across builds**

同一块内屏上交替启动两个版本。每轮各预热 2 次、计时 20 次。每组三轮共 132 份响应逐字节相同。下表单位为毫秒。这次只测单屏。双屏另用临时虚拟屏核对主屏模式列表，跳过副屏的查询与完整枚举结果一致。双屏测试只验证结果。

Both builds alternated on one internal panel. In each set of three rounds, all 132 responses matched byte for byte, including two warm-ups and 20 timed calls per build per round. Values are in milliseconds. A separate correctness test with a temporary virtual display confirmed that the main display mode list matched full enumeration. That test did not time multiple displays.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.28.0 JSON | 50.93 / 59.39 | 51.15 / 57.65 | 49.04 / 58.67 |
| MacBento 0.27.0 JSON | 46.46 / 50.55 | 46.56 / 50.64 | 45.90 / 50.58 |

首组各轮中位数的中位数为 0.28 版 50.93 毫秒，0.27 版 46.46 毫秒。交换程序包参数位置再测三轮，得到下表。第二组的中位数分别为 50.60 与 46.91 毫秒。

The initial medians of round medians were 50.93 ms on 0.28 and 46.46 ms on 0.27. We swapped the bundle arguments for three more rounds, shown below. The second set gave 50.60 and 46.91 ms respectively.

| 交换参数 / Reversed arguments | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.28.0 JSON | 49.73 / 58.43 | 50.60 / 58.45 | 50.67 / 61.63 |
| MacBento 0.27.0 JSON | 46.91 / 54.37 | 47.05 / 51.36 | 45.88 / 58.62 |

## MacBento 0.27.0 显示模式筛选、同步变化量、拖动区域和文本工具 / Mode filters, relative sync, snap areas and text codecs

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.27.0 (`0a2458d`) · MacBento 0.26.0 (`7989d51`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

基准脚本使用 `--main-display`，对两款应用执行 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 26.87 和 82.92 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, all 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 26.87 and 82.92 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.27.0 | 26.79 / 31.26 | 26.87 / 30.81 | 29.13 / 40.23 |
| BetterDisplay 5.3.3 | 82.52 / 95.14 | 82.92 / 89.61 | 85.36 / 115.87 |

**单次命令的资源峰值 / Per-command resource use**

另用 `/usr/bin/time -l` 运行相同查询。每轮交替执行，双方各预热两次，再各测 20 次。每格按顺序列出三轮中位数。计数只覆盖新启动的查询进程。已运行的应用和其他服务消耗的资源未计入。

A separate run prefixed the same query with `/usr/bin/time -l`. Each round alternated the tools and included two warm-ups and 20 measured calls per tool. Each cell lists the three round medians in order. Only the new command process is measured. Work done in existing applications and services is excluded.

| 指标 / Metric | MacBento 0.27.0 | BetterDisplay 5.3.3 |
|---|---:|---:|
| 记账内存峰值 / Peak footprint (MiB) | 2.797 / 2.797 / 2.797 | 13.266 / 13.282 / 13.282 |
| 驻留内存峰值 / Maximum RSS (MiB) | 11.922 / 11.922 / 11.922 | 45.734 / 45.766 / 45.766 |
| 完成的指令 / Instructions retired (millions) | 89.848 / 89.879 / 89.912 | 468.135 / 468.128 / 467.871 |
| 处理器周期 / Cycles elapsed (millions) | 31.058 / 30.437 / 31.110 | 170.251 / 168.834 / 173.089 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.27.0 | MacBento 0.26.0 |
|---|---:|---:|
| CPU (%) | 0.036 (0.001–0.089) | 0.038 (0.001–0.091) |
| 系统记账内存 / Physical footprint (MiB) | 13.624 (13.557–13.633) | 13.812 (13.744–13.819) |
| 驻留内存 / RSS (MiB) | 59.188 (58.923–62.530) | 58.923 (58.757–61.842) |
| 中断唤醒 / Interrupt wakeups per second | 0.250 (0.050–0.550) | 0.250 (0.050–0.600) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

未打开菜单、声音或活动监控。系统记账内存中位数比上版低 0.188 MiB。驻留内存高 0.265 MiB。短时测量不代表长期表现。通用压缩包为 7,268,444 字节，增加 119,035 字节。

The menu, Sound and Activity stayed closed. Median physical footprint was 0.188 MiB lower. Median RSS was 0.265 MiB higher. Short runs do not establish long-term behavior. The universal archive grew by 119,035 bytes to 7,268,444 bytes.

**活动监控开关十轮 / Ten Activity visibility cycles**

单独运行一次 `activity.swift`，每轮读取 540 至 551 个进程。十次隐藏后，快照和两条趋势均已清空。首次使用前记账内存为 1.954 MiB，末轮隐藏两秒后为 2.813 MiB。测试包括分配器与运行时，不含界面、排序或进程详情。

One standalone run of `activity.swift` read 540–551 processes per cycle. All ten hides cleared the snapshot and both histories. Physical footprint was 1.954 MiB before first use and 2.813 MiB two seconds after the final hide. The probe includes allocator and runtime overhead and excludes UI, sorting and process details.

**同版结构化与文本查询 / JSON and text in one build**

用 `--json` 对比同一版 MacBento。两种写法都只请求主屏尺寸。JSON 还核对并返回屏幕身份与逐项状态。读数含启动、查询、编码、输出和退出，不含测试脚本解析结果的时间。单位为毫秒。每轮各测 20 次。

With `--json`, both commands request only the main display resolution. The JSON path also resolves the display identity and includes per-field status. Timings cover launch, lookup, encoding, output and exit. Validation in the benchmark is outside the timer. Each round measures 20 calls per format in milliseconds.

| 入口 / Format | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| JSON | 50.36 / 84.45 | 49.06 / 56.09 | 50.97 / 59.02 |
| 文本 / Text | 29.32 / 38.01 | 30.12 / 36.13 | 28.68 / 36.73 |

**两版 JSON 查询 / JSON across builds**

同一块内屏上交替启动两个版本。每轮各预热 2 次、计时 20 次。每组三轮共 132 份响应逐字节相同。下表单位为毫秒。这次只测单屏。双屏另用临时虚拟屏核对主屏模式列表，跳过副屏的查询与完整枚举结果一致。双屏测试只验证结果。

Both builds alternated on one internal panel. In each set of three rounds, all 132 responses matched byte for byte, including two warm-ups and 20 timed calls per build per round. Values are in milliseconds. A separate correctness test with a temporary virtual display confirmed that the main display mode list matched full enumeration. That test did not time multiple displays.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.27.0 JSON | 49.83 / 59.41 | 48.62 / 60.81 | 50.51 / 62.64 |
| MacBento 0.26.0 JSON | 44.69 / 51.27 | 46.63 / 49.79 | 45.46 / 48.32 |

首组各轮中位数的中位数为 0.27 版 49.83 毫秒，0.26 版 45.46 毫秒。交换程序包参数位置再测三轮，得到下表。第二组的中位数分别为 49.49 与 45.66 毫秒。

The initial medians of round medians were 49.83 ms on 0.27 and 45.46 ms on 0.26. We swapped the bundle arguments for three more rounds, shown below. The second set gave 49.49 and 45.66 ms respectively.

| 交换参数 / Reversed arguments | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.27.0 JSON | 49.49 / 63.83 | 49.92 / 57.52 | 49.29 / 57.97 |
| MacBento 0.26.0 JSON | 46.33 / 54.65 | 45.66 / 50.00 | 45.57 / 50.16 |

## MacBento 0.26.0 主屏查询、画中画方案、虚拟屏复制和进程跳转 / Main display queries, picture-in-picture setups, virtual display copies and process navigation

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.26.0 (`7989d51`) · MacBento 0.25.0 (`4b3b388`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

基准脚本使用 `--main-display`，对两款应用执行 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 27.61 和 81.84 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, all 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 27.61 and 81.84 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.26.0 | 28.31 / 32.86 | 27.61 / 31.62 | 26.15 / 31.28 |
| BetterDisplay 5.3.3 | 83.62 / 94.48 | 81.84 / 93.95 | 80.93 / 92.15 |

**单次命令的资源峰值 / Per-command resource use**

另用 `/usr/bin/time -l` 运行相同查询。每轮交替执行，双方各预热两次，再各测 20 次。每格按顺序列出三轮中位数。计数只覆盖新启动的查询进程。已运行的应用和其他服务消耗的资源未计入。

A separate run prefixed the same query with `/usr/bin/time -l`. Each round alternated the tools and included two warm-ups and 20 measured calls per tool. Each cell lists the three round medians in order. Only the new command process is measured. Work done in existing applications and services is excluded.

| 指标 / Metric | MacBento 0.26.0 | BetterDisplay 5.3.3 |
|---|---:|---:|
| 记账内存峰值 / Peak footprint (MiB) | 2.844 / 2.844 / 2.844 | 12.782 / 12.774 / 12.782 |
| 驻留内存峰值 / Maximum RSS (MiB) | 12.000 / 12.000 / 12.000 | 45.719 / 45.727 / 45.711 |
| 完成的指令 / Instructions retired (millions) | 89.849 / 89.806 / 89.816 | 467.254 / 467.382 / 466.992 |
| 处理器周期 / Cycles elapsed (millions) | 30.789 / 30.605 / 30.448 | 169.979 / 167.814 / 168.226 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.26.0 | MacBento 0.25.0 |
|---|---:|---:|
| CPU (%) | 0.000 (0.000–0.001) | 0.000 (0.000–0.001) |
| 系统记账内存 / Physical footprint (MiB) | 13.662 (13.626–13.673) | 13.849 (13.813–13.865) |
| 驻留内存 / RSS (MiB) | 63.219 (63.219–63.437) | 63.016 (63.016–63.250) |
| 中断唤醒 / Interrupt wakeups per second | 0.000 (0.000–0.050) | 0.000 (0.000–0.100) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

未打开菜单、声音或活动监控。系统记账内存中位数比上版低 0.187 MiB。驻留内存高 0.203 MiB。短时测量不代表长期表现。通用压缩包为 7,149,409 字节，增加 96,251 字节。

The menu, Sound and Activity stayed closed. Median physical footprint was 0.187 MiB lower. Median RSS was 0.203 MiB higher. Short runs do not establish long-term behavior. The universal archive grew by 96,251 bytes to 7,149,409 bytes.

**同版结构化与文本查询 / JSON and text in one build**

用 `--json` 对比同一版 MacBento。两种写法都只请求主屏尺寸。JSON 还核对并返回屏幕身份与逐项状态。读数含启动、查询、编码、输出和退出，不含测试脚本解析结果的时间。单位为毫秒。每轮各测 20 次。

With `--json`, both commands request only the main display resolution. The JSON path also resolves the display identity and includes per-field status. Timings cover launch, lookup, encoding, output and exit. Validation in the benchmark is outside the timer. Each round measures 20 calls per format in milliseconds.

| 入口 / Format | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| JSON | 49.50 / 59.65 | 51.24 / 60.55 | 49.85 / 57.32 |
| 文本 / Text | 27.64 / 33.17 | 30.88 / 39.13 | 29.23 / 33.04 |

**两版 JSON 查询 / JSON across builds**

同一块内屏上交替启动两个版本。每轮各预热 2 次、计时 20 次。每组三轮共 132 份响应逐字节相同。下表单位为毫秒。这次只测单屏。双屏另用临时虚拟屏核对主屏模式列表，跳过副屏的查询与完整枚举结果一致。双屏测试只验证结果。

Both builds alternated on one internal panel. Within each set of three rounds, all 132 responses matched byte for byte, including two warm-ups and 20 timed calls per build per round. Values are in milliseconds. A separate correctness test with a temporary virtual display confirmed that the main display mode list matched full enumeration. That test did not time multiple displays.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.26.0 JSON | 50.04 / 56.40 | 50.01 / 58.21 | 52.09 / 61.48 |
| MacBento 0.25.0 JSON | 48.17 / 56.61 | 45.52 / 49.38 | 46.65 / 55.06 |

首组三轮中位数的中位数为 0.26 版 50.04 毫秒，0.25 版 46.65 毫秒。交换两个程序包的参数位置再测三轮，得到下表。第二组的中位数分别为 45.69 与 44.64 毫秒。本次单屏测量未显示新版提速。

The initial medians of round medians were 50.04 ms on 0.26 and 46.65 ms on 0.25. We then swapped the bundle arguments for three more rounds, shown below. The second set gave 45.69 and 44.64 ms respectively. Neither set showed a speedup on one display.

| 交换参数 / Reversed arguments | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.26.0 JSON | 45.69 / 49.55 | 47.22 / 50.87 | 44.70 / 51.65 |
| MacBento 0.25.0 JSON | 43.87 / 48.87 | 44.64 / 50.31 | 47.19 / 50.16 |

## MacBento 0.25.0 外屏动作、JSON 命令、检测图与录屏画质 / Monitor actions, JSON commands, test patterns and recording quality

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.25.0 (`4b3b388`) · MacBento 0.24.0 (`65cf05e`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

基准脚本使用 `--main-display`，对两款应用执行 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 26.77 和 78.06 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, all 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 26.77 and 78.06 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.25.0 | 25.32 / 30.28 | 26.90 / 31.10 | 26.77 / 30.56 |
| BetterDisplay 5.3.3 | 77.24 / 89.26 | 78.06 / 83.61 | 80.61 / 91.70 |

**单次命令的资源峰值 / Per-command resource use**

另用 `/usr/bin/time -l` 运行相同查询。每轮交替执行，双方各预热两次，再各测 20 次。每格按顺序列出三轮中位数。计数只覆盖新启动的查询进程。已运行的应用和其他服务消耗的资源未计入。

A separate run prefixed the same query with `/usr/bin/time -l`. Each round alternated the tools and included two warm-ups and 20 measured calls per tool. Each cell lists the three round medians in order. Only the new command process is measured. Work done in existing applications and services is excluded.

| 指标 / Metric | MacBento 0.25.0 | BetterDisplay 5.3.3 |
|---|---:|---:|
| 记账内存峰值 / Peak footprint (MiB) | 2.891 / 2.891 / 2.891 | 12.704 / 12.673 / 12.704 |
| 驻留内存峰值 / Maximum RSS (MiB) | 12.000 / 12.000 / 12.000 | 45.703 / 45.656 / 45.688 |
| 完成的指令 / Instructions retired (millions) | 89.093 / 89.083 / 89.104 | 465.467 / 465.309 / 465.964 |
| 处理器周期 / Cycles elapsed (millions) | 30.691 / 30.479 / 30.475 | 168.111 / 169.099 / 170.223 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.25.0 | MacBento 0.24.0 |
|---|---:|---:|
| CPU (%) | 0.000 (0.000–0.052) | 0.000 (0.000–0.049) |
| 系统记账内存 / Physical footprint (MiB) | 13.548 (13.548–13.610) | 13.548 (13.548–13.603) |
| 驻留内存 / RSS (MiB) | 36.875 (36.136–36.875) | 36.609 (35.968–36.609) |
| 中断唤醒 / Interrupt wakeups per second | 0.000 (0.000–0.200) | 0.000 (0.000–0.200) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

未打开菜单、声音或活动监控。两版的系统记账内存中位数均为 13.548 MiB。驻留内存高 0.266 MiB。短时测量不代表长期表现。通用压缩包为 7,053,158 字节，增加 142,059 字节。

The menu, Sound and Activity stayed closed. Median physical footprint was 13.548 MiB on both builds. Median RSS was 0.266 MiB higher. Short runs do not establish long-term behavior. The universal archive grew by 142,059 bytes to 7,053,158 bytes.

**同版结构化与文本查询 / JSON and text in one build**

用 `--json` 对比同一版 MacBento。两种写法都只请求主屏尺寸。JSON 还核对并返回屏幕身份与逐项状态。读数含启动、查询、编码、输出和退出，不含测试脚本解析结果的时间。单位为毫秒。每轮各测 20 次。

With `--json`, both commands request only the main display resolution. The JSON path also resolves the display identity and includes per-field status. Timings cover launch, lookup, encoding, output and exit. Validation in the benchmark is outside the timer. Each round measures 20 calls per format in milliseconds.

| 入口 / Format | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| JSON | 50.29 / 60.59 | 50.41 / 59.77 | 51.77 / 58.32 |
| 文本 / Text | 31.35 / 33.42 | 29.32 / 44.79 | 29.49 / 32.59 |

## MacBento 0.24.0 分项同步、虚拟屏自动化、画中画指针与时间换算 / Group routing, virtual screen automation, picture-in-picture pointer and time conversion

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.24.0 (`65cf05e`) · MacBento 0.23.0 (`87e59a7`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

基准脚本使用 `--main-display`，对两款应用执行 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 27.28 和 81.03 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, all 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 27.28 and 81.03 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.24.0 | 29.85 / 31.22 | 27.28 / 31.16 | 26.20 / 31.66 |
| BetterDisplay 5.3.3 | 80.02 / 91.24 | 81.03 / 87.84 | 81.88 / 95.02 |

**单次命令的资源峰值 / Per-command resource use**

另用 `/usr/bin/time -l` 运行相同查询。每轮交替执行，双方各预热两次，再各测 20 次。每格按顺序列出三轮中位数。计数只覆盖新启动的查询进程。已运行的应用和其他服务消耗的资源未计入。

A separate run prefixed the same query with `/usr/bin/time -l`. Each round alternated the tools and included two warm-ups and 20 measured calls per tool. Each cell lists the three round medians in order. Only the new command process is measured. Work done in existing applications and services is excluded.

| 指标 / Metric | MacBento 0.24.0 | BetterDisplay 5.3.3 |
|---|---:|---:|
| 记账内存峰值 / Peak footprint (MiB) | 2.813 / 2.813 / 2.813 | 12.657 / 12.649 / 12.673 |
| 驻留内存峰值 / Maximum RSS (MiB) | 11.953 / 11.953 / 11.953 | 45.656 / 45.648 / 45.672 |
| 完成的指令 / Instructions retired (millions) | 88.956 / 88.964 / 88.943 | 465.125 / 463.705 / 464.758 |
| 处理器周期 / Cycles elapsed (millions) | 30.409 / 30.402 / 30.130 | 166.767 / 167.565 / 166.044 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.24.0 | MacBento 0.23.0 |
|---|---:|---:|
| CPU (%) | 0.001 (0.000–0.044) | 0.001 (0.000–0.047) |
| 系统记账内存 / Physical footprint (MiB) | 13.634 (13.604–13.653) | 13.684 (13.628–13.690) |
| 驻留内存 / RSS (MiB) | 46.243 (45.679–46.871) | 46.221 (45.974–46.808) |
| 中断唤醒 / Interrupt wakeups per second | 0.100 (0.050–0.300) | 0.150 (0.050–0.300) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

未打开菜单、声音或活动监控。系统记账内存中位数比上版低 0.050 MiB。驻留内存高 0.022 MiB。短时测量不代表长期表现。通用压缩包为 6,911,099 字节，增加 125,621 字节。

The menu, Sound and Activity stayed closed. Median physical footprint was 0.050 MiB lower. Median RSS was 0.022 MiB higher. Short runs do not establish long-term behavior. The universal archive grew by 125,621 bytes to 6,911,099 bytes.

**按需换算 / On-demand conversion**

按上方“搜索框解析”步骤运行。旧版只编入该版的 QuickCalculation 和 UnitConversion。每组启动七次。两版交替先后顺序。每行取七次的中位数，时间列另列范围。内存包括首次载入所需的系统库与缓存。这里测的是独立程序，不能直接加到菜单栏占用上。

The search field probe above ran seven fresh processes per scenario, alternating version order. The older parser uses only its QuickCalculation and UnitConversion sources. Rows show medians, plus the range of mean call times. Footprint deltas include initial framework and cache costs in this probe. They cannot be added to the menu bar measurements.

| 场景 / Scenario | 版本 / Version | 每次微秒 / µs per call | 4 次后 / After 4 (KiB) | 10,000 次后 / After 10,000 (KiB) |
|---|---|---:|---:|---:|
| 普通搜索 / Search | 0.24.0 | 1.489 (1.429–1.781) | 80 | 256 |
| 普通搜索 / Search | 0.23.0 | 1.554 (1.527–2.716) | 112 | 288 |
| 算式和单位 / Math and units | 0.24.0 | 9.148 (8.870–9.313) | 416 | 528 |
| 算式和单位 / Math and units | 0.23.0 | 9.026 (8.949–9.390) | 400 | 560 |
| 日期转时间戳 / Date to timestamp | 0.24.0 | 21.954 (21.823–23.083) | 688 | 1120 |

[0.21.0 至 0.23.0 的逐版测试 / Version results from 0.21.0 to 0.23.0](History21.md)

[0.18.0 至 0.20.0 的逐版测试 / Version results from 0.18.0 to 0.20.0](History18.md)

[0.1.0 至 0.17.0 的逐版测试与双屏样本 / Version results and dual-display samples from 0.1.0 to 0.17.0](History.md)

## 活动监控开关测试 / Activity visibility test

`activity.swift` 仅编入正式采样代码。它模拟页面显示与隐藏，读取实际整机和进程计数。只输出进程数和基准进程自身的记账内存。它不启动应用，不显示窗口，也不测排序或绘制开销。

`activity.swift` links the production sampling code and simulates visibility changes. It reads live system and process counters and prints only counts and the probe's physical footprint. It does not launch the app, render windows or measure sorting.

```sh
tmp=$(mktemp -d)
a=Sources/MacBento/Activity
swiftc -O -parse-as-library "$a/ActivitySession.swift" "$a/SystemMeter.swift" "$a/ProcessMeter.swift" Benchmarks/activity.swift -o "$tmp/activity"
for run in 1 2 3; do "$tmp/activity" || break; done
```

默认开关十轮。运行 `"$tmp/activity" 60` 可连续测试六十轮。可选轮数为 1 至 600。每次隐藏后立即检查快照和两条趋势。250 毫秒后再查一次，末轮额外等待一个刷新周期。

The probe runs ten cycles by default. Run `"$tmp/activity" 60` for sixty cycles. Choose 1–600 cycles. It checks the frame and both histories immediately after hiding, again after 250 ms and one extra refresh interval after the last cycle.

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.10.0 (`76ded6d`)

每个独立进程开关 10 次，刷新间隔 2 秒。每次等待 CPU 和内存趋势都有数据，再读取内存并模拟隐藏。每轮读到 501–515 个进程。表中列出 3 个独立进程的中位数和范围。

Each of three fresh processes cycled visibility ten times at a two-second refresh interval. Each visible reading required both CPU and memory trends and a nonempty snapshot. Snapshots contained 501–515 processes. The table shows medians and ranges across processes.

| 阶段 / Stage | 记账内存 / Physical footprint (MiB) |
|---|---:|
| 创建会话前 / Before creating a session | 1.938 (1.922–1.938) |
| 首次显示 / First visible sample with trends | 2.391 (2.329–2.407) |
| 首次隐藏 250 毫秒后 / 250 ms after first hide | 2.391 (2.360–2.407) |
| 第五次隐藏 250 毫秒后 / 250 ms after fifth hide | 2.594 (2.516–2.594) |
| 第十次隐藏 250 毫秒后 / 250 ms after tenth hide | 2.704 (2.672–2.704) |
| 再等待 2 秒 / After two more seconds | 2.704 (2.672–2.704) |

30 次隐藏时，快照和两条趋势均立即清空。250 毫秒后及末次多等 2 秒后仍为空。按进程计算，末次读数比创建会话前高 0.766 MiB（中位数）。此数值包含 Swift 运行时及分配器开销。清空数据后，记账内存没有回到起点。

In all 30 cycles the snapshot and both histories were empty immediately and 250 ms after hiding. Each final check two seconds later also passed. The median final increase within each process was 0.766 MiB over the pre-session reading. This figure includes Swift runtime and allocator costs. Clearing the data did not restore the initial footprint.

另取一个独立进程，将 `cycles` 从 10 改为 60。第 30、40、50 次隐藏后的读数均为 2.860 MiB。第 60 次隐藏后为 2.782 MiB，再等两秒为 2.547 MiB。60 次数据清空检查都通过了。这一轮未见持续线性增长。

A separate run changed only `cycles` from 10 to 60 in the probe. Hidden footprint was 2.860 MiB at cycles 30, 40 and 50, then 2.782 MiB at cycle 60 and 2.547 MiB two seconds later. All 60 cleanup checks passed. This run showed no sustained linear growth.

## 离线音频处理 / Offline audio processing

在仓库根目录执行。只编译测量程序和 `AudioDSP.c`，无需打开应用或连接音频设备。

Run from the repository root. This builds only the benchmark and `AudioDSP.c`. It needs no running app or audio device.

```sh
env -i PATH="$PATH" HOME="$HOME" TMPDIR="$TMPDIR" /bin/sh -eu -c '
target=$(mktemp -d)
clang -O3 -Wall -Wextra -Werror -I Sources/AudioDSP/include Benchmarks/audio.c Sources/AudioDSP/AudioDSP.c -o "$target/audio"
"$target/audio"
'
```

2026-12-13 · Apple M4 · macOS 27.0 (26A428) · Apple clang 21.0.0 · arm64 · AudioDSP `8a5ddc1`

合成 48 kHz 交错立体声，四秒循环含强弱两种电平。每块 256 帧，对应 5,333.333 微秒。中性使用默认参数。另一组开启十段均衡、压缩器和噪声门。均衡增益从低频到高频为 `2, 2, 1, -1, -2, -1, 1, 2, 2, 1` dB。

The synthetic 48 kHz interleaved stereo loop alternates loud and quiet passages over four seconds. Each 256-frame block spans 5,333.333 µs. Neutral uses defaults. The second workload enables compression, a noise gate and ten EQ bands set to `2, 2, 1, -1, -2, -1, 1, 2, 2, 1` dB from low to high.

每轮交替先后顺序。每种负载都新建处理器，先预热 750 块，再连续计时 12,000 块。用单调时钟包围单次 `MBProcessorRender` 调用。编译、生成输入、校验和排序均在计时外。P95 和 P99 按升序取第 11,400 和 11,880 个值。P99 占比等于 P99 除以单块时长。

Workload order alternates by round. Each workload starts with a fresh processor, warms up for 750 blocks and measures 12,000 consecutive blocks. A monotonic clock brackets each `MBProcessorRender` call. Compilation, input generation, validation and sorting are outside the timer. P95 and P99 use sorted ranks 11,400 and 11,880. The budget percentage divides P99 by the block duration.

| 负载 / Workload | 轮 / Run | 有效块 / Valid blocks | 中位数 / Median (µs) | P95 (µs) | P99 (µs) | P99 占比 / Budget | 超时块 / Overruns |
|---|---:|---:|---:|---:|---:|---:|---:|
| 中性 / Neutral | 1 | 12000 | 1.708 | 2.209 | 2.625 | 0.049% | 0 |
| 均衡与动态 / EQ + dynamics | 1 | 12000 | 7.042 | 8.584 | 9.083 | 0.170% | 0 |
| 均衡与动态 / EQ + dynamics | 2 | 12000 | 7.000 | 7.166 | 8.667 | 0.163% | 0 |
| 中性 / Neutral | 2 | 12000 | 1.000 | 1.042 | 1.125 | 0.021% | 0 |
| 中性 / Neutral | 3 | 12000 | 1.000 | 1.042 | 1.125 | 0.021% | 0 |
| 均衡与动态 / EQ + dynamics | 3 | 12000 | 7.000 | 7.166 | 8.458 | 0.159% | 0 |

72,000 个计时块全部有效。双声道输出均有信号，样本有限且在 ±1 内。中性输出与输入逐样本一致，调音后双声道均改变。累计帧数正确，未检测到削波。任一检查失败即停止，不剔除慢样本。这项离线测量无法判断实际播放稳定性或端到端延迟，也未对比其他产品。

All 72,000 timed blocks passed validation. Both channels had nonzero energy and finite samples within ±1. Neutral reproduced every input sample. Tuning changed both channels. Frame counts matched and clipping stayed clear. Any failed check stops the run. Slow samples are retained. The results cover offline computation only. Playback reliability, end-to-end latency and other products were not measured.
