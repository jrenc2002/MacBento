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
MACBENTO_APP=dist/0.25.0/MacBento.app swift Benchmarks/resolution.swift --main-display
MACBENTO_APP=dist/0.25.0/MacBento.app MACBENTO_BASELINE=dist/0.24.0/MacBento.app swift Benchmarks/resolution.swift --main-display
```

默认两边均执行 `get -resolution`。指定主屏时，两边均执行 `get -displayWithMainStatus -resolution`。两种查询分开比较。每轮交替先后顺序，每款先预热两次，再各测 20 次。计时包含创建进程、读取输出和等待退出。输出须与系统逻辑尺寸一致。若前后屏幕数、主屏编号或主屏分辨率不同，本轮作废。

Both executables receive `get -resolution` by default or `get -displayWithMainStatus -resolution` in explicit main-display mode. Keep the two workloads separate. Order alternates each round. Two warm-ups precede 20 timed runs per app. Each time includes process launch, output collection and exit. Both results must match the logical resolution. The script discards a run if the display count, primary display ID or primary resolution differs at the end.

用 `MACBENTO_APP=dist/0.25.0/MacBento.app swift Benchmarks/resolution.swift --json` 测量同一版的两种主屏查询。先取消 `MACBENTO_BASELINE`。此模式只启动指定的 MacBento。计时后另行核对 JSON 中的编号、状态、属性和尺寸。

Run the command above with `--json` and no `MACBENTO_BASELINE` to compare a JSON request with a text query in the same MacBento build. Only MacBento is invoked. Checks for display ID, status, property and dimensions run after timing.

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

## MacBento 0.23.0 虚拟屏、截图标注、电池趋势和画中画暂停 / Virtual screens, markup, battery trends and picture-in-picture pause

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.23.0 (`87e59a7`) · MacBento 0.22.0 (`57926f6`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

基准脚本使用 `--main-display`，对两款应用执行 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 26.70 和 80.77 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, all 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 26.70 and 80.77 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.23.0 | 27.04 / 31.52 | 25.03 / 30.27 | 26.70 / 31.23 |
| BetterDisplay 5.3.3 | 80.77 / 89.02 | 77.66 / 83.29 | 82.61 / 95.01 |

**单次命令的资源峰值 / Per-command resource use**

另用 `/usr/bin/time -l` 运行相同查询。每轮交替执行，双方各预热两次，再各测 20 次。每格按顺序列出三轮中位数。计数只覆盖新启动的查询进程。已运行的应用和其他服务消耗的资源未计入。

A separate run prefixed the same query with `/usr/bin/time -l`. Each round alternated the tools and included two warm-ups and 20 measured calls per tool. Each cell lists the three round medians in order. Only the new command process is measured. Work done in existing applications and services is excluded.

| 指标 / Metric | MacBento 0.23.0 | BetterDisplay 5.3.3 |
|---|---:|---:|
| 记账内存峰值 / Peak footprint (MiB) | 2.813 / 2.813 / 2.813 | 12.548 / 12.548 / 12.548 |
| 驻留内存峰值 / Maximum RSS (MiB) | 11.906 / 11.906 / 11.906 | 45.508 / 45.508 / 45.500 |
| 完成的指令 / Instructions retired (millions) | 88.191 / 88.197 / 88.189 | 462.112 / 462.358 / 462.231 |
| 处理器周期 / Cycles elapsed (millions) | 30.147 / 30.126 / 30.105 | 166.648 / 166.948 / 165.935 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.23.0 | MacBento 0.22.0 |
|---|---:|---:|
| CPU (%) | 0.000 (0.000–0.001) | 0.000 (0.000–0.001) |
| 系统记账内存 / Physical footprint (MiB) | 13.595 (13.595–13.621) | 13.563 (13.563–13.603) |
| 驻留内存 / RSS (MiB) | 67.594 (67.592–67.594) | 67.500 (67.500–67.505) |
| 中断唤醒 / Interrupt wakeups per second | 0.000 (0.000–0.050) | 0.000 (0.000–0.100) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

未打开菜单、声音或活动监控。系统记账内存中位数比上版高 0.032 MiB。驻留内存高 0.094 MiB。短时测量不代表长期表现。通用压缩包为 6,785,478 字节，增加 175,634 字节。

The menu, Sound and Activity stayed closed. Median physical footprint was 0.032 MiB higher. Median RSS was 0.094 MiB higher. Short runs do not establish long-term behavior. The universal archive grew by 175,634 bytes to 6,785,478 bytes.

**活动监控开关十轮 / Ten Activity visibility cycles**

用同一份 `activity.swift` 分别编入两版采样代码。每组同时启动两个独立进程，共三组。每个进程开关十轮，每轮读到 550 至 561 个进程。表中各组读数为首次使用前和末轮隐藏后再等两秒的记账内存，单位 MiB。最后一列取三组增量的中位数。

The same probe linked each version’s sampler. We ran three pairs of fresh processes concurrently within each pair. Each process cycled visibility ten times and read 550–561 processes per cycle. Each pair of values shows physical footprint in MiB before first use and two seconds after the final hide. The last column gives the median of the three increases.

| 版本 / Version | 1 | 2 | 3 | 增量中位数 / Median increase |
|---|---:|---:|---:|---:|
| 0.23.0 | 1.954 → 2.610 | 1.954 → 2.657 | 1.969 → 2.751 | 0.703 |
| 0.22.0 | 1.969 → 2.610 | 1.969 → 2.657 | 1.969 → 2.704 | 0.688 |

60 轮都在隐藏时清空了快照和两条趋势。系统记账内存没有回到起点。两版进程行均为 64 字节。新版按上轮缺测数预留快照与计数表容量。本次未选中进程，未读取线程和父子关系。此测试含 Swift 运行时与分配器开销，不含界面和排序。

All 60 hides cleared the frame and both histories. Footprint stayed above baseline. Both versions use 64 bytes per row. The new sampler sizes rows and counters based on the previous failed read count. No row was selected, so thread and family queries stayed inactive. The probe includes Swift runtime and allocator costs and excludes UI and sorting.

**模拟进程 / Synthetic processes**

按上方的进程列表测量步骤，每种场景运行六组。三版依次启动，每组用一种不同顺序。每组总行数和抽样校验和一致。表中列出六组中位数。时间列为每帧平均微秒。内存列为抽样最大记账内存增量，单位 KiB。

Using the process list benchmark above, we ran each case six times with three versions in all six orders, one at a time. Row counts and sample checksums matched for all three versions. Each cell gives the median of six runs. Time is mean microseconds per frame. Memory is the largest sampled footprint increase in KiB.

| 场景 / Case | 时间 / µs 0.23.0 | 时间 / µs 0.22.0 | 时间 / µs 0.21.0 | 内存 / KiB 0.23.0 | 内存 / KiB 0.22.0 | 内存 / KiB 0.21.0 |
|---|---:|---:|---:|---:|---:|---:|
| 固定 / stable | 12.370 | 12.035 | 31.125 | 272.0 | 272.0 | 320.0 |
| 部分不可读 / missing | 12.280 | 12.050 | 26.585 | 288.0 | 288.0 | 288.0 |
| 少量替换 / churn | 21.850 | 21.335 | 31.950 | 304.0 | 320.0 | 368.0 |
| 完全替换 / replace | 43.100 | 42.410 | 50.705 | 288.0 | 432.0 | 464.0 |
| 反复增减 / spike | 9.465 | 10.660 | 18.790 | 272.0 | 336.0 | 320.0 |

进程数反复增减时，内存增量比 0.22.0 低 64 KiB，每帧少用 1.195 微秒。其他四组内存增量持平或更低，每帧多用 0.230 至 0.690 微秒。基准不含逐进程的系统调用、界面与排序。

Compared with 0.22.0, repeated size changes used 64 KiB less memory and 1.195 fewer microseconds per frame. The other four cases used the same or less memory and took 0.230 to 0.690 more microseconds per frame. This benchmark excludes per-process system calls, UI and sorting.

## MacBento 0.22.0 放大率、传输色彩、录屏音源和进程采样 / Magnification, display link formats, recording audio and process sampling

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.22.0 (`57926f6`) · MacBento 0.21.0 (`de50686`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

基准脚本使用 `--main-display`，对两款应用执行 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 29.08 和 78.99 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, all 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 29.08 and 78.99 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.22.0 | 29.08 / 31.91 | 30.05 / 31.20 | 28.67 / 32.10 |
| BetterDisplay 5.3.3 | 77.58 / 91.66 | 83.94 / 92.41 | 78.99 / 98.96 |

**单次命令的资源峰值 / Per-command resource use**

另用 `/usr/bin/time -l` 运行相同查询。每轮交替执行，双方各预热两次，再各测 20 次。每格按顺序列出三轮中位数。计数只覆盖新启动的查询进程。已运行的应用和其他服务消耗的资源未计入。

A separate run prefixed the same query with `/usr/bin/time -l`. Each round alternated the tools and included two warm-ups and 20 measured calls per tool. Each cell lists the three round medians in order. Only the new command process is measured. Work done in existing applications and services is excluded.

| 指标 / Metric | MacBento 0.22.0 | BetterDisplay 5.3.3 |
|---|---:|---:|
| 记账内存峰值 / Peak footprint (MiB) | 2.813 / 2.813 / 2.813 | 12.532 / 12.540 / 12.524 |
| 驻留内存峰值 / Maximum RSS (MiB) | 11.875 / 11.875 / 11.875 | 45.484 / 45.500 / 45.492 |
| 完成的指令 / Instructions retired (millions) | 87.255 / 87.258 / 87.255 | 461.570 / 461.475 / 461.512 |
| 处理器周期 / Cycles elapsed (millions) | 29.741 / 29.590 / 29.547 | 166.163 / 165.572 / 165.943 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.22.0 | MacBento 0.21.0 |
|---|---:|---:|
| CPU (%) | 0.000 (0.000–0.001) | 0.000 (0.000–0.001) |
| 系统记账内存 / Physical footprint (MiB) | 13.445 (13.389–13.470) | 13.695 (13.639–13.725) |
| 驻留内存 / RSS (MiB) | 67.297 (67.297–67.297) | 67.578 (67.578–67.594) |
| 中断唤醒 / Interrupt wakeups per second | 0.000 (0.000–0.050) | 0.000 (0.000–0.100) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

未打开菜单、声音或活动监控。系统记账内存中位数比上版低 0.250 MiB。驻留内存低 0.281 MiB。短时测量不代表长期表现。通用压缩包为 6,609,844 字节，增加 115,491 字节。

The menu, Sound and Activity stayed closed. Median physical footprint was 0.250 MiB lower. Median RSS was 0.281 MiB lower. Short runs do not establish long-term behavior. The universal archive grew by 115,491 bytes to 6,609,844 bytes.

**活动监控开关十轮 / Ten Activity visibility cycles**

用同一份 `activity.swift` 分别编入两版采样代码。每组同时启动两个独立进程，共三组。每个进程开关十轮，每轮读到 507 至 513 个进程。表中各组读数为首次使用前和末轮隐藏后再等两秒的记账内存，单位 MiB。最后一列取三组增量的中位数。

The same probe linked each version’s sampler. We ran three pairs of fresh processes concurrently within each pair. Each process cycled visibility ten times and read 507–513 processes per cycle. Each pair of values shows physical footprint in MiB before first use and two seconds after the final hide. The last column gives the median of the three increases.

| 版本 / Version | 1 | 2 | 3 | 增量中位数 / Median increase |
|---|---:|---:|---:|---:|
| 0.22.0 | 1.969 → 2.751 | 1.969 → 2.704 | 1.969 → 2.672 | 0.735 |
| 0.21.0 | 1.954 → 2.766 | 1.954 → 2.719 | 1.954 → 2.719 | 0.765 |

60 轮都在隐藏时清空了快照和两条趋势。系统记账内存没有回到起点。进程行从 80 缩至 64 字节。计数表改按可读进程数缩容。本次未选中进程，未读取线程和父子关系。此测试含 Swift 运行时与分配器开销，不含界面和排序。

All 60 hides cleared the frame and both histories. Footprint stayed above baseline. Process rows shrank from 80 to 64 bytes. Counter storage now shrinks based on readable processes. No row was selected, so thread and family queries stayed inactive. The probe includes Swift runtime and allocator costs and excludes UI and sorting.

**模拟进程 / Synthetic processes**

按上方的进程列表测量步骤，每种场景运行五组。两版串行启动，每组交换先后顺序。每组总行数和抽样校验和一致。表中列出五组中位数。时间列为每帧平均微秒。内存列为抽样最大记账内存增量，单位 KiB。

Using the process list benchmark above, we ran five pairs per case, one version at a time, alternating the order. Row counts and sample checksums matched in every pair. Each cell gives the median of five runs. Time is mean microseconds per frame. Memory is the largest sampled footprint increase in KiB.

| 场景 / Case | 时间 / µs 0.22.0 | 时间 / µs 0.21.0 | 内存 / KiB 0.22.0 | 内存 / KiB 0.21.0 |
|---|---:|---:|---:|---:|
| 固定 / stable | 12.03 | 30.29 | 272.0 | 320.0 |
| 部分不可读 / missing | 12.28 | 27.04 | 288.0 | 288.0 |
| 少量替换 / churn | 21.74 | 31.31 | 320.0 | 368.0 |
| 完全替换 / replace | 44.08 | 53.84 | 416.0 | 528.0 |
| 反复增减 / spike | 10.63 | 18.36 | 336.0 | 320.0 |

编号固定时，每帧从 30.29 缩至 12.03 微秒。数量反复增减时，新版多占 16 KiB。模拟读数排除了逐进程的系统调用、界面与排序。结果只适用于采样代码和上述输入。

With fixed IDs the time per frame fell from 30.29 to 12.03 microseconds. The new build used 16 KiB more when counts repeatedly changed. Simulated readings exclude per-process system calls, UI and sorting. These results apply to the sampler and inputs above.

## MacBento 0.21.0 画面保护、拖动分屏、单位换算和进程详情 / Picture protection, window snapping, unit conversion and process details

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.21.0 (`de50686`) · MacBento 0.20.0 (`bc4333f`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

基准脚本使用 `--main-display`，对两款应用执行 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 26.86 和 80.70 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, all 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 26.86 and 80.70 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.21.0 | 26.97 / 30.51 | 26.86 / 30.74 | 26.57 / 30.71 |
| BetterDisplay 5.3.3 | 75.48 / 84.33 | 80.82 / 91.62 | 80.70 / 93.21 |

**单次命令的资源峰值 / Per-command resource use**

另用 `/usr/bin/time -l` 运行相同查询。每轮交替执行，双方各预热两次，再各测 20 次。每格按顺序列出三轮中位数。计数只覆盖新启动的查询进程。已运行的应用和其他服务消耗的资源未计入。

A separate run prefixed the same query with `/usr/bin/time -l`. Each round alternated the tools and included two warm-ups and 20 measured calls per tool. Each cell lists the three round medians in order. Only the new command process is measured. Work done in existing applications and services is excluded.

| 指标 / Metric | MacBento 0.21.0 | BetterDisplay 5.3.3 |
|---|---:|---:|
| 记账内存峰值 / Peak footprint (MiB) | 2.797 / 2.797 / 2.797 | 12.524 / 12.548 / 12.540 |
| 驻留内存峰值 / Maximum RSS (MiB) | 11.844 / 11.844 / 11.844 | 45.617 / 45.656 / 45.633 |
| 完成的指令 / Instructions retired (millions) | 87.085 / 87.071 / 87.084 | 460.296 / 461.476 / 460.976 |
| 处理器周期 / Cycles elapsed (millions) | 29.671 / 29.726 / 29.796 | 165.797 / 166.514 / 165.866 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.21.0 | MacBento 0.20.0 |
|---|---:|---:|
| CPU (%) | 0.001 (0.000–0.032) | 0.002 (0.000–0.035) |
| 系统记账内存 / Physical footprint (MiB) | 13.496 (13.423–13.548) | 13.552 (13.501–13.553) |
| 驻留内存 / RSS (MiB) | 52.301 (38.841–57.953) | 51.891 (38.841–56.287) |
| 中断唤醒 / Interrupt wakeups per second | 0.050 (0.000–0.300) | 0.100 (0.000–1.599) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

未打开菜单、声音或活动监控。系统记账内存中位数比上版低 0.056 MiB。驻留内存高 0.410 MiB。短时测量不代表长期表现。通用压缩包为 6,494,353 字节，增加 185,048 字节。

The menu, Sound and Activity stayed closed. Median physical footprint was 0.056 MiB lower. Median RSS was 0.410 MiB higher. Short runs do not establish long-term behavior. The universal archive grew by 185,048 bytes to 6,494,353 bytes.

**活动监控开关十轮 / Ten Activity visibility cycles**

用同一份 `activity.swift` 分别编入两版采样代码。每组同时启动两个独立进程，共三组。每个进程开关十轮，每轮读到 552 至 562 个进程。表中各组读数为首次使用前和末轮隐藏后再等两秒的记账内存，单位 MiB。最后一列取三组增量的中位数。

The same probe linked each version’s sampler. We ran three pairs of fresh processes concurrently within each pair. Each process cycled visibility ten times and read 552–562 processes per cycle. Each pair of values shows physical footprint in MiB before first use and two seconds after the final hide. The last column gives the median of the three increases.

| 版本 / Version | 1 | 2 | 3 | 增量中位数 / Median increase |
|---|---:|---:|---:|---:|
| 0.21.0 | 1.954 → 2.672 | 1.938 → 2.672 | 1.954 → 2.672 | 0.718 |
| 0.20.0 | 1.985 → 2.891 | 1.969 → 2.641 | 1.985 → 2.610 | 0.672 |

60 轮都在隐藏时清空了快照和两条趋势。系统记账内存没有回到起点。新版在进程行中加入启动时刻，每行占用的字节数不变。本次未选中进程，未读取线程和父子关系。此测试含 Swift 运行时与分配器开销，不含界面和排序。

All 60 hides cleared the frame and both histories. Footprint stayed above baseline. The new process row carries a start timestamp without changing its stride. No row was selected, so thread and family queries stayed inactive. The probe includes Swift runtime and allocator costs and excludes UI and sorting.

## MacBento 0.20.0 屏幕识别、取色、电视电源与自动化 / Screen recognition, image palette, TV power and automation

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.20.0 (`bc4333f`) · MacBento 0.19.0 (`8bebe8b`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

基准脚本使用 `--main-display`，对两款应用执行 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 32.02 和 93.96 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, all 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 32.02 and 93.96 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.20.0 | 28.19 / 34.91 | 32.41 / 40.42 | 32.02 / 43.31 |
| BetterDisplay 5.3.3 | 81.92 / 95.24 | 94.82 / 113.63 | 93.96 / 116.32 |

**单次命令的资源峰值 / Per-command resource use**

另用 `/usr/bin/time -l` 运行相同查询。每轮交替执行，双方各预热两次，再各测 20 次。每格按顺序列出三轮中位数。计数只覆盖新启动的查询进程。已运行的应用和其他服务消耗的资源未计入。

A separate run prefixed the same query with `/usr/bin/time -l`. Each round alternated the tools and included two warm-ups and 20 measured calls per tool. Each cell lists the three round medians in order. Only the new command process is measured. Work done in existing applications and services is excluded.

| 指标 / Metric | MacBento 0.20.0 | BetterDisplay 5.3.3 |
|---|---:|---:|
| 记账内存峰值 / Peak footprint (MiB) | 2.813 / 2.813 / 2.813 | 13.126 / 13.118 / 13.126 |
| 驻留内存峰值 / Maximum RSS (MiB) | 11.891 / 11.891 / 11.891 | 45.641 / 45.664 / 45.695 |
| 完成的指令 / Instructions retired (millions) | 87.032 / 87.543 / 87.100 | 466.085 / 470.158 / 464.577 |
| 处理器周期 / Cycles elapsed (millions) | 32.759 / 32.651 / 31.316 | 191.497 / 197.121 / 182.415 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.20.0 | MacBento 0.19.0 |
|---|---:|---:|
| CPU (%) | 0.072 (0.053–0.116) | 0.069 (0.057–0.112) |
| 系统记账内存 / Physical footprint (MiB) | 13.546 (13.546–13.565) | 13.597 (13.572–13.599) |
| 驻留内存 / RSS (MiB) | 22.907 (14.499–23.362) | 23.025 (14.612–23.424) |
| 中断唤醒 / Interrupt wakeups per second | 0.400 (0.250–0.500) | 0.300 (0.200–0.500) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

未打开菜单、声音或活动监控。系统记账内存中位数比上版低 0.051 MiB。驻留内存低 0.118 MiB。CPU 中位数高 0.003 个百分点。每秒中断唤醒多 0.1 次。短时测量不代表长期表现。通用压缩包为 6,309,305 字节，增加 203,287 字节。

The menu, Sound and Activity stayed closed. Median physical footprint was 0.051 MiB lower. Median RSS was 0.118 MiB lower. Median CPU increased by 0.003 percentage points and interrupt wakeups by 0.1 per second. Short runs do not establish long-term behavior. The universal archive grew by 203,287 bytes to 6,309,305 bytes.

**活动监控开关十轮 / Ten Activity visibility cycles**

用同一份 `activity.swift` 分别编入两版采样代码。每组同时启动两个独立进程，共三组。每个进程开关十轮，每轮读到 479 至 511 个进程。表中各组读数为首次使用前和末轮隐藏后再等两秒的记账内存，单位 MiB。最后一列取三组增量的中位数。

The same probe linked each version’s sampler. We ran three pairs of fresh processes concurrently within each pair. Each process cycled visibility ten times and read 479–511 processes per cycle. Each pair of values shows physical footprint in MiB before first use and two seconds after the final hide. The last column gives the median of the three increases.

| 版本 / Version | 1 | 2 | 3 | 增量中位数 / Median increase |
|---|---:|---:|---:|---:|
| 0.20.0 | 1.985 → 2.407 | 1.985 → 2.391 | 2.000 → 2.391 | 0.406 |
| 0.19.0 | 1.985 → 2.407 | 1.954 → 2.391 | 1.969 → 2.407 | 0.437 |

60 轮都在隐藏时清空了快照和两条趋势。系统记账内存没有回到起点。两版使用同一份采样代码。读数差异不代表功能改进。此测试含 Swift 运行时与分配器开销，不含界面和排序。

All 60 hides cleared the frame and both histories. Footprint stayed above baseline. Both builds used identical sampling code. The difference does not establish an improvement. The probe includes Swift runtime and allocator costs and excludes UI and sorting.

## MacBento 0.19.0 色彩预设、整屏目标、音量键与电池页 / Color presets, display capture, volume keys and battery panel

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.19.0 (`8bebe8b`) · MacBento 0.18.0 (`0b21a80`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

基准脚本使用 `--main-display`，对两款应用执行 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 30.25 和 88.78 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, all 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 30.25 and 88.78 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.19.0 | 30.42 / 34.00 | 30.25 / 44.56 | 27.07 / 32.48 |
| BetterDisplay 5.3.3 | 88.78 / 99.06 | 90.94 / 102.00 | 83.63 / 87.61 |

**单次命令的资源峰值 / Per-command resource use**

另用 `/usr/bin/time -l` 运行相同查询。每轮交替执行，双方各预热两次，再各测 20 次。每格按顺序列出三轮中位数。计数只覆盖新启动的查询进程。已运行的应用和其他服务消耗的资源未计入。

A separate run prefixed the same query with `/usr/bin/time -l`. Each round alternated the tools and included two warm-ups and 20 measured calls per tool. Each cell lists the three round medians in order. Only the new command process is measured. Work done in existing applications and services is excluded.

| 指标 / Metric | MacBento 0.19.0 | BetterDisplay 5.3.3 |
|---|---:|---:|
| 记账内存峰值 / Peak footprint (MiB) | 2.844 / 2.844 / 2.844 | 12.540 / 12.532 / 12.524 |
| 驻留内存峰值 / Maximum RSS (MiB) | 11.875 / 11.875 / 11.875 | 45.531 / 45.523 / 45.516 |
| 完成的指令 / Instructions retired (millions) | 85.665 / 85.666 / 85.658 | 459.719 / 459.545 / 459.739 |
| 处理器周期 / Cycles elapsed (millions) | 29.541 / 29.612 / 29.354 | 169.029 / 166.615 / 166.887 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.19.0 | MacBento 0.18.0 |
|---|---:|---:|
| CPU (%) | 0.000 (0.000–0.001) | 0.000 (0.000–0.001) |
| 系统记账内存 / Physical footprint (MiB) | 13.563 (13.532–13.579) | 13.579 (13.548–13.595) |
| 驻留内存 / RSS (MiB) | 67.406 (67.062–67.406) | 67.406 (67.406–67.406) |
| 中断唤醒 / Interrupt wakeups per second | 0.000 (0.000–0.050) | 0.000 (0.000–0.050) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

未打开菜单、声音或活动监控。系统记账内存中位数比上版低 0.016 MiB。两版驻留内存中位数均为 67.406 MiB。短时测量的范围有重叠，不足以推断长期差异。通用压缩包为 6,106,018 字节，增加 181,259 字节。

The menu, Sound and Activity stayed closed. Median physical footprint was 0.016 MiB lower. Median RSS was 67.406 MiB for both versions. The ranges overlap and these short runs cannot establish a lasting difference. The universal archive grew by 181,259 bytes to 6,106,018 bytes.

**活动监控开关十轮 / Ten Activity visibility cycles**

用同一份 `activity.swift` 分别编入两版采样代码。每组同时启动两个独立进程，共三组。每个进程开关十轮，每轮读到 524 至 533 个进程。表中各组读数为首次使用前和末轮隐藏后再等两秒的记账内存，单位 MiB。最后一列取三组增量的中位数。

The same probe linked each version’s sampler. We ran three pairs of fresh processes concurrently within each pair. Each process cycled visibility ten times and read 524–533 processes per cycle. Each pair of values shows physical footprint in MiB before first use and two seconds after the final hide. The last column gives the median of the three increases.

| 版本 / Version | 1 | 2 | 3 | 增量中位数 / Median increase |
|---|---:|---:|---:|---:|
| 0.19.0 | 1.954 → 2.563 | 1.954 → 2.626 | 1.954 → 2.704 | 0.672 |
| 0.18.0 | 1.954 → 2.579 | 1.954 → 2.610 | 1.954 → 2.657 | 0.656 |

60 轮都在隐藏时清空了快照和两条趋势。系统记账内存没有回到起点。两版使用同一份采样代码。本轮新版的增量中位数高 0.016 MiB，范围有重叠。此测试含 Swift 运行时与分配器开销，不含界面和排序。

All 60 hides cleared the frame and both histories. Footprint stayed above baseline. Both builds used identical sampling code. The new build’s median increase was 0.016 MiB higher, with overlapping ranges. The probe includes Swift runtime and allocator costs and excludes UI and sorting.

## MacBento 0.18.0 缩放范围、媒体键、双窗与电量提醒 / Scale limits, media keys, paired windows and battery alerts

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.18.0 (`0b21a80`) · MacBento 0.17.0 (`040f74f`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

基准脚本使用 `--main-display`，对两款应用执行 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 27.24 和 75.80 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, all 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 27.24 and 75.80 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.18.0 | 24.13 / 28.21 | 27.41 / 29.62 | 27.24 / 29.52 |
| BetterDisplay 5.3.3 | 75.80 / 83.13 | 74.55 / 82.14 | 75.80 / 89.64 |

**单次命令的资源峰值 / Per-command resource use**

另用 `/usr/bin/time -l` 运行相同查询。每轮交替执行，双方各预热两次，再各测 20 次。每格按顺序列出三轮中位数。计数只覆盖新启动的查询进程。已运行的应用和其他服务消耗的资源未计入。

A separate run prefixed the same query with `/usr/bin/time -l`. Each round alternated the tools and included two warm-ups and 20 measured calls per tool. Each cell lists the three round medians in order. Only the new command process is measured. Work done in existing applications and services is excluded.

| 指标 / Metric | MacBento 0.18.0 | BetterDisplay 5.3.3 |
|---|---:|---:|
| 记账内存峰值 / Peak footprint (MiB) | 2.860 / 2.860 / 2.860 | 13.157 / 13.173 / 13.157 |
| 驻留内存峰值 / Maximum RSS (MiB) | 11.922 / 11.922 / 11.922 | 45.484 / 45.508 / 45.500 |
| 完成的指令 / Instructions retired (millions) | 85.560 / 85.566 / 85.571 | 459.445 / 460.061 / 459.879 |
| 处理器周期 / Cycles elapsed (millions) | 29.639 / 29.339 / 29.390 | 165.967 / 166.681 / 166.079 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.18.0 | MacBento 0.17.0 |
|---|---:|---:|
| CPU (%) | 0.001 (0.000–0.044) | 0.000 (0.000–0.046) |
| 系统记账内存 / Physical footprint (MiB) | 13.522 (13.501–13.534) | 14.910 (14.892–14.920) |
| 驻留内存 / RSS (MiB) | 34.141 (31.747–34.859) | 37.375 (33.966–38.286) |
| 中断唤醒 / Interrupt wakeups per second | 0.050 (0.000–0.200) | 0.050 (0.000–0.200) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

未打开菜单、声音或活动监控。系统记账内存中位数比上版低 1.388 MiB。驻留内存低 3.234 MiB。短时测量不代表长期表现。通用压缩包为 5,924,759 字节，增加 147,084 字节。

The menu, Sound and Activity stayed closed. Median physical footprint was 1.388 MiB lower. Median RSS was 3.234 MiB lower. Short runs do not establish long-term behavior. The universal archive grew by 147,084 bytes to 5,924,759 bytes.

两版均未开启顶排媒体键或电量提醒。0.18.0 程序记录的构建 SDK 为 27.2，0.17.0 记录为 14.0。两版最低系统均为 14.0。旧版在本轮与上次运行时的内存读数不同。请用本轮同步读数比较，不把变化归因于单项优化。

Both builds kept media keys and battery alerts off. The recorded build SDK changed from 14.0 to 27.2. Both target macOS 14.0. The older build measured differently in its previous run. Use the paired readings here. These differences cannot be attributed to a single optimization.

**活动监控开关十轮 / Ten Activity visibility cycles**

用同一份 `activity.swift` 分别编入两版采样代码。每组同时启动两个独立进程，共三组。每个进程开关十轮，每轮读到 513 至 540 个进程。表中各组读数为首次使用前和末轮隐藏后再等两秒的记账内存，单位 MiB。最后一列取三组增量的中位数。

The same probe linked each version’s sampler. We ran three trials. Each started a fresh pair of processes side by side. Each process cycled visibility ten times and read 513–540 processes per cycle. Each pair of values shows physical footprint in MiB before first use and two seconds after the final hide. The last column gives the median of the three increases.

| 版本 / Version | 1 | 2 | 3 | 增量中位数 / Median increase |
|---|---:|---:|---:|---:|
| 0.18.0 | 1.969 → 2.704 | 1.954 → 2.735 | 1.985 → 2.391 | 0.735 |
| 0.17.0 | 1.985 → 2.813 | 1.954 → 2.907 | 1.969 → 2.407 | 0.828 |

60 轮都在隐藏时清空了快照和两条趋势。系统记账内存没有回到起点。新版的增量中位数降低 0.093 MiB。两版读数范围有重叠。此测试含 Swift 运行时与分配器开销，不含界面和排序。

All 60 hides cleared the frame and both histories. Footprint stayed above baseline. The median increase fell by 0.093 MiB. The ranges overlap. The probe includes Swift runtime and allocator costs and excludes UI and sorting.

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
