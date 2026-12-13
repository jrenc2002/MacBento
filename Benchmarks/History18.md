# 0.18.0 至 0.20.0 性能数据 / Performance results for 0.18.0 through 0.20.0

[返回当前测试与复现步骤 / Current results and reproduction](README.md)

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
