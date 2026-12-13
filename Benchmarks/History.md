# 早期性能数据 / Earlier performance results

[返回当前测试与复现步骤 / Current results and reproduction](README.md)

## MacBento 0.17.0 选档、排列、图片转换和电视遥控 / Scale keys, layout, image export and TV remote

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.17.0 (`b522953`) · MacBento 0.16.0 (`8719c69`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

基准脚本使用 `--main-display`，对两款应用执行 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 25.64 和 79.30 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, all 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 25.64 and 79.30 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.17.0 | 25.64 / 29.58 | 26.53 / 30.54 | 25.28 / 30.05 |
| BetterDisplay 5.3.3 | 79.69 / 84.41 | 78.50 / 90.86 | 79.30 / 90.17 |

**单次命令的资源峰值 / Per-command resource use**

另用 `/usr/bin/time -l` 运行相同查询。每轮交替执行，双方各预热两次，再各测 20 次。每格按顺序列出三轮中位数。计数只覆盖新启动的查询进程。已运行的应用和其他服务消耗的资源未计入。

A separate run prefixed the same query with `/usr/bin/time -l`. Each round alternated the tools and included two warm-ups and 20 measured calls per tool. Each cell lists the three round medians in order. Only the new command process is measured. Work done in existing applications and services is excluded.

| 指标 / Metric | MacBento 0.17.0 | BetterDisplay 5.3.3 |
|---|---:|---:|
| 记账内存峰值 / Peak footprint (MiB) | 2.813 / 2.813 / 2.813 | 12.649 / 12.634 / 12.704 |
| 驻留内存峰值 / Maximum RSS (MiB) | 11.906 / 11.906 / 11.906 | 45.461 / 45.461 / 45.523 |
| 完成的指令 / Instructions retired (millions) | 85.173 / 85.146 / 85.176 | 458.148 / 459.229 / 459.925 |
| 处理器周期 / Cycles elapsed (millions) | 29.730 / 29.448 / 29.336 | 167.947 / 168.074 / 166.705 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.17.0 | MacBento 0.16.0 |
|---|---:|---:|
| CPU (%) | 0.000 (0.000–0.000) | 0.000 (0.000–0.001) |
| 系统记账内存 / Physical footprint (MiB) | 13.437 (13.398–13.438) | 13.704 (13.664–13.704) |
| 驻留内存 / RSS (MiB) | 67.953 (67.952–67.953) | 68.234 (68.234–68.234) |
| 中断唤醒 / Interrupt wakeups per second | 0.000 (0.000–0.050) | 0.000 (0.000–0.050) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

未打开菜单、声音或活动监控。系统记账内存中位数比上版低 0.267 MiB。驻留内存低 0.281 MiB。短时测量不代表长期表现。通用压缩包为 5,777,675 字节，增加 201,244 字节。

The menu, Sound and Activity stayed closed. Median physical footprint was 0.267 MiB lower. Median RSS was 0.281 MiB lower. Short runs do not establish long-term behavior. The universal archive grew by 201,244 bytes to 5,777,675 bytes.

**活动监控 / Activity**

独立运行 `activity.swift`，每轮可读进程数为 542 至 545。首次采样前记账内存为 1.938 MiB。显示、隐藏十轮后再等一个刷新周期，读数为 2.876 MiB。每次隐藏均清空快照和两条趋势。采样进程仍多占 0.938 MiB。测试未加载界面。

The standalone `activity.swift` probe read 542–545 processes. Its physical footprint rose from 1.938 MiB to 2.876 MiB one refresh interval after ten show and hide cycles. The frame and both histories cleared on every hide. The sampler retained an additional 0.938 MiB. This test excludes UI rendering.

**图片转换 / Image export**

独立编译图片导出代码。每个进程复制示例图 `Packaging/Arrangement.png`（1316 × 1436），按最长边 960 像素、质量 85% 逐张导出 JPEG，每份 94744 字节。分别测 1 张和 20 张。每组 3 次，表中为中位数和范围。

A standalone probe resized separate copies of the 1316 × 1436 sample to a 960-pixel longest edge at 85% JPEG quality. Each output was 94744 bytes. Cells show the median and range from three fresh processes per batch size.

| 张数 / Files | 导出前 / Before MiB | 进程峰值 / Peak MiB | 结束后 / After MiB | 总耗时 / Total ms |
|---:|---:|---:|---:|---:|
| 1 | 2.047 (2.047–2.079) | 17.813 (17.813–17.860) | 4.579 (4.579–4.626) | 34.40 (30.96–35.01) |
| 20 | 2.266 (2.266–2.297) | 19.626 (19.610–19.673) | 5.829 (5.829–5.891) | 310.01 (300.22–312.67) |

进程记账内存峰值含运行时启动、文件准备与系统编码器。结束后等 500 毫秒再读取内存。耗时仅计导出。结果不包含界面，不代表原尺寸、其他格式或大图峰值。

Lifetime peak footprint includes process startup, file preparation and the system codec. Final readings follow a 500 ms pause. Only export time is measured. The test excludes UI and does not characterize larger sources, other formats or full-size exports.

```sh
tmp=$(mktemp -d)
a=Sources/MacBento
swiftc -O -parse-as-library "$a/Capture/PinnedImage.swift" "$a/Images/ImageExport.swift" "$a/Images/ImageExportBatch.swift" \
  "$a/Pixel/PixelColor.swift" "$a/Pixel/ImagePalette.swift" Benchmarks/images.swift -o "$tmp/images"
for n in 1 20 20 1 1 20; do "$tmp/images" "$n" || break; done
```

## MacBento 0.16.0 输入源、色彩收藏、图片置顶和防休眠 / Inputs, profiles, pins and idle sleep prevention

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.16.0 (`8719c69`) · MacBento 0.15.0 (`845ecb0`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

基准脚本使用 `--main-display`，对两款应用执行 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 26.79 和 76.88 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, all 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 26.79 and 76.88 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.16.0 | 25.54 / 31.36 | 28.45 / 32.09 | 26.79 / 30.93 |
| BetterDisplay 5.3.3 | 76.88 / 91.10 | 79.25 / 87.95 | 76.34 / 85.62 |

**单次命令的资源峰值 / Per-command resource use**

另用 `/usr/bin/time -l` 运行相同查询。每轮交替执行，双方各预热两次，再各测 20 次。每格按顺序列出三轮中位数。计数只覆盖新启动的查询进程。已运行的应用和其他服务消耗的资源未计入。

A separate run prefixed the same query with `/usr/bin/time -l`. Each round alternated the tools and included two warm-ups and 20 measured calls per tool. Each cell lists the three round medians in order. Only the new command process is measured. Work done in existing applications and services is excluded.

| 指标 / Metric | MacBento 0.16.0 | BetterDisplay 5.3.3 |
|---|---:|---:|
| 记账内存峰值 / Peak footprint (MiB) | 2.876 / 2.876 / 2.876 | 13.149 / 13.134 / 13.118 |
| 驻留内存峰值 / Maximum RSS (MiB) | 11.984 / 11.984 / 11.984 | 45.547 / 45.539 / 45.516 |
| 完成的指令 / Instructions retired (millions) | 84.401 / 84.397 / 84.423 | 460.531 / 460.434 / 459.939 |
| 处理器周期 / Cycles elapsed (millions) | 28.847 / 28.986 / 29.039 | 165.367 / 165.728 / 164.904 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.16.0 | MacBento 0.15.0 |
|---|---:|---:|
| CPU (%) | 0.014 (0.000–0.040) | 0.015 (0.000–0.040) |
| 系统记账内存 / Physical footprint (MiB) | 13.338 (13.313–13.400) | 13.267 (13.220–13.383) |
| 驻留内存 / RSS (MiB) | 58.469 (58.058–60.342) | 58.359 (57.955–60.264) |
| 中断唤醒 / Interrupt wakeups per second | 0.150 (0.000–0.300) | 0.150 (0.000–0.300) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

未打开菜单、声音或活动监控。系统记账内存中位数比上版高 0.071 MiB。驻留内存高 0.110 MiB。两项内存范围都与上版重叠。短时测量不代表长期表现。通用压缩包为 5,576,431 字节，增加 252,947 字节。

The menu, Sound and Activity stayed closed. Median physical footprint was 0.071 MiB higher. Median RSS was 0.110 MiB higher. Both memory ranges overlap with the previous version. Short runs do not establish long-term behavior. The universal archive grew by 252,947 bytes to 5,576,431 bytes.

**活动监控 / Activity**

独立运行 `activity.swift`，每轮可读进程数为 530 至 534。首次采样前记账内存为 1.938 MiB。显示、隐藏十轮后再等一个刷新周期，读数为 2.829 MiB。每次隐藏均清空快照和两条趋势。采样进程仍多占 0.891 MiB。测试未加载界面。

The standalone `activity.swift` probe read 530–534 processes. Its physical footprint rose from 1.938 MiB to 2.829 MiB one refresh interval after ten show and hide cycles. The frame and both histories cleared on every hide. The sampler retained an additional 0.891 MiB. This test excludes UI rendering.

## MacBento 0.15.0 自定菜单栏与磁盘速率 / Custom menu and disk rates

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.15.0 (`845ecb0`) · MacBento 0.14.0 (`287774c`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

基准脚本使用 `--main-display`，对两款应用执行 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 31.33 和 93.25 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, all 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 31.33 and 93.25 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.15.0 | 31.33 / 66.21 | 36.85 / 56.99 | 29.24 / 37.60 |
| BetterDisplay 5.3.3 | 103.06 / 366.61 | 93.25 / 188.47 | 90.54 / 95.97 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.15.0 | MacBento 0.14.0 |
|---|---:|---:|
| CPU (%) | 0.007 (0.001–0.082) | 0.007 (0.001–0.088) |
| 系统记账内存 / Physical footprint (MiB) | 13.563 (13.499–13.567) | 13.577 (13.531–13.598) |
| 驻留内存 / RSS (MiB) | 33.025 (28.153–33.354) | 33.089 (27.346–33.427) |
| 中断唤醒 / Interrupt wakeups per second | 0.100 (0.050–0.450) | 0.050 (0.050–0.450) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

未打开菜单、声音或活动监控。系统记账内存中位数比上版低 0.014 MiB。驻留内存低 0.064 MiB。两项内存范围都与上版重叠。每秒中断唤醒的中位数多 0.05 次。短时测量不代表长期表现。通用压缩包为 5,323,484 字节，增加 120,581 字节。

The menu, Sound and Activity stayed closed. Median physical footprint was 0.014 MiB lower. Median RSS was 0.064 MiB lower. Both memory ranges overlap with the previous version. The median interrupt wakeup rate increased by 0.05 per second. Short runs do not establish long-term behavior. The universal archive grew by 120,581 bytes to 5,323,484 bytes.

**活动监控 / Activity**

独立运行 `activity.swift`，每轮可读进程数为 531 至 541。首次采样前记账内存为 1.938 MiB。显示、隐藏十轮后再等一个刷新周期，读数为 2.891 MiB。每次隐藏均清空快照和两条趋势。采样进程仍多占 0.953 MiB。测试未加载界面。测试期间另有发布测试在编译，进程数随之变化。

The standalone `activity.swift` probe read 531–541 processes. Its physical footprint rose from 1.938 MiB to 2.891 MiB one refresh interval after ten show and hide cycles. The frame and both histories cleared on every hide. The sampler retained an additional 0.953 MiB. This test excludes UI rendering. A concurrent release test build contributed to the varying process count.

## MacBento 0.14.0 模式保护与按需读数 / Mode protection and on-demand readings

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.14.0 (`287774c`) · MacBento 0.13.0 (`d6d9ed5`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

基准脚本使用 `--main-display`，对两款应用执行 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 27.14 和 75.12 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, the probe runs `get -displayWithMainStatus -resolution` in both apps. All 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 27.14 and 75.12 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.14.0 | 28.91 / 30.56 | 27.14 / 31.37 | 26.10 / 30.58 |
| BetterDisplay 5.3.3 | 75.30 / 85.36 | 74.66 / 91.72 | 75.12 / 89.04 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.14.0 | MacBento 0.13.0 |
|---|---:|---:|
| CPU (%) | 0.027 (0.000–0.059) | 0.025 (0.000–0.059) |
| 系统记账内存 / Physical footprint (MiB) | 13.479 (13.438–13.495) | 13.512 (13.470–13.514) |
| 驻留内存 / RSS (MiB) | 62.344 (60.526–62.673) | 61.953 (60.275–62.255) |
| 中断唤醒 / Interrupt wakeups per second | 0.250 (0.000–0.350) | 0.250 (0.000–0.400) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

模式保护保持默认关闭。系统记账内存中位数比上版低 0.033 MiB。驻留内存高 0.391 MiB，CPU 高 0.002 个百分点。三项范围都与上版重叠。短时测量无法判断长期趋势。通用压缩包为 5,202,903 字节，增加 111,346 字节。

Mode protection remained off by default. Median physical footprint was 0.033 MiB lower in this sample. Median RSS was 0.391 MiB higher and CPU was up 0.002 percentage points. All three ranges overlap with the previous version. Short runs cannot establish a lasting change. The universal archive grew by 111,346 bytes to 5,202,903 bytes.

**活动监控 / Activity**

独立运行 `activity.swift`，每轮可读进程数为 521 至 525。首次采样前记账内存为 1.922 MiB。显示、隐藏十轮后再等一个刷新周期，读数为 2.532 MiB。每次隐藏均清空快照和两条趋势。采样进程仍多占 0.610 MiB。测试未加载界面。

The standalone `activity.swift` probe read 521–525 processes. Its physical footprint rose from 1.922 MiB to 2.532 MiB one refresh interval after ten show and hide cycles. The frame and both histories cleared on every hide. The sampler retained an additional 0.610 MiB. This test excludes UI rendering.

## MacBento 0.13.0 苹果快捷指令与搜索计算 / Apple Shortcuts and calculator

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.13.0 (`d6d9ed5`) · MacBento 0.12.0 (`510586e`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

用 `--main-display` 启动基准脚本。脚本向两款应用发送 `get -displayWithMainStatus -resolution`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 28.18 和 83.64 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, the probe runs `get -displayWithMainStatus -resolution` in both apps. All 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 28.18 and 83.64 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.13.0 | 28.18 / 32.46 | 26.75 / 32.67 | 29.18 / 32.71 |
| BetterDisplay 5.3.3 | 84.89 / 96.07 | 83.23 / 97.25 | 83.64 / 88.81 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.13.0 | MacBento 0.12.0 |
|---|---:|---:|
| CPU (%) | 0.025 (0.019–0.076) | 0.024 (0.021–0.071) |
| 系统记账内存 / Physical footprint (MiB) | 13.413 (13.392–13.436) | 13.621 (13.610–13.650) |
| 驻留内存 / RSS (MiB) | 60.476 (59.496–61.295) | 62.182 (61.462–62.322) |
| 中断唤醒 / Interrupt wakeups per second | 0.300 (0.100–0.350) | 0.200 (0.100–0.350) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

系统记账内存比上版低 0.208 MiB。CPU 中位数高 0.001 个百分点。中断唤醒每秒多 0.100 次。短时测量不代表长期表现。通用压缩包为 5,091,557 字节，增加 213,112 字节。

The median physical footprint was 0.208 MiB lower in this sample. Median CPU rose by 0.001 percentage points and interrupt wakeups by 0.100 per second. Short runs do not establish long-term behavior. The universal archive grew by 213,112 bytes to 5,091,557 bytes.

**活动监控 / Activity**

独立运行 `activity.swift`，每轮可读进程数为 529 至 534。首次采样前记账内存为 1.907 MiB。显示、隐藏十轮后再等一个刷新周期，读数为 2.516 MiB。每次隐藏均清空快照和两条趋势。采样进程仍多占 0.609 MiB。测试未加载界面。

The standalone `activity.swift` probe read 529–534 processes. Its physical footprint rose from 1.907 MiB to 2.516 MiB one refresh interval after ten show and hide cycles. The frame and both histories cleared on every hide. The sampler retained an additional 0.609 MiB. This test excludes UI rendering.

## MacBento 0.12.0 网格与缩放 / Grid tiling and scaling

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.12.0 (`510586e`) · MacBento 0.11.1 (`92f5155`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

两款应用使用 `--main-display`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 30.52 和 85.54 毫秒。BetterDisplay 有一个可见普通窗口，排除两款应用的空闲资源对比。

With `--main-display`, all 20 timed calls per program per round returned 1710 × 1107. Cells give the median and 95th percentile in milliseconds. The medians of the round medians were 30.52 and 85.54 ms. BetterDisplay had one visible standard window, so the idle comparison below covers only MacBento builds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.12.0 | 31.40 / 34.78 | 30.52 / 34.93 | 27.27 / 31.83 |
| BetterDisplay 5.3.3 | 89.71 / 99.61 | 85.54 / 100.00 | 82.50 / 100.32 |

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版使用独立标识和临时签名。启动参数为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。只有内屏在线，铰链为 0°，内屏保持唤醒。静置 30 秒后同步采样三轮，每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Both versions used isolated identifiers, ad hoc signatures and the flags above. The only online display was the awake internal panel. The hinge read 0°. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at every boundary. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.12.0 | MacBento 0.11.1 |
|---|---:|---:|
| CPU (%) | 0.000 (0.000–0.000) | 0.000 (0.000–0.001) |
| 系统记账内存 / Physical footprint (MiB) | 13.313 (13.313–13.313) | 13.532 (13.531–13.532) |
| 驻留内存 / RSS (MiB) | 69.453 (69.453–69.453) | 69.688 (69.686–69.688) |
| 中断唤醒 / Interrupt wakeups per second | 0.000 (0.000–0.050) | 0.000 (0.000–0.050) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

本次系统记账内存中位数下降 0.219 MiB。短时采样无法证明长期零开销。通用压缩包为 4,878,445 字节，增加 128,094 字节。

The median physical footprint was 0.219 MiB lower in this run. A short sample cannot establish sustained zero overhead. The universal archive grew by 128,094 bytes to 4,878,445 bytes.

**活动监控 / Activity**

独立运行 `activity.swift`，每轮可读进程数为 508 至 520。首次使用前记账内存为 1.922 MiB。连续十轮显示、隐藏后再等一个刷新周期，读数为 2.594 MiB。每轮隐藏后快照和两条趋势均为空。采样程序仍多占 0.672 MiB。此测试未加载界面。

A standalone `activity.swift` run saw 508–520 readable processes. Physical footprint rose from 1.922 MiB before first use to 2.594 MiB one refresh interval after the tenth visibility cycle. The frame and both histories cleared after every hide. The sampling process retained an extra 0.672 MiB. This test excludes UI rendering.

## MacBento 0.11.1 按需加载工作区 / On-demand workspace

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.11.1 (`92f5155`) · MacBento 0.11.0 (`28c82bd`) · BetterDisplay 5.3.3

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

模拟合盖是唯一后台功能。只有内屏在线，铰链为 0°，睡眠未勾选，屏幕保持唤醒。两版各用独立标识和临时签名。启动参数均为 `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`。首次打开工具前，0.11.1 只启动合盖控制器。0.11.0 同时加载工作区。

Simulated lid closure was the sole background feature. The only online display was the awake internal panel. The hinge read 0° and sleep was unchecked. Both apps used the flags above, separate bundle IDs and ad hoc signatures. Before the first interaction, 0.11.1 starts only the lid controller. Version 0.11.0 also loads the workspace.

等待 30 秒后同步采样三轮。每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数与范围。

After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at all boundaries. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.11.1 | MacBento 0.11.0 |
|---|---:|---:|
| CPU (%) | 0.039 (0.000–0.062) | 0.044 (0.000–0.082) |
| 系统记账内存 / Physical footprint (MiB) | 13.470 (13.407–13.517) | 14.312 (14.251–14.347) |
| 驻留内存 / RSS (MiB) | 60.875 (60.223–60.962) | 61.269 (60.176–61.547) |
| 中断唤醒 / Interrupt wakeups per second | 0.150 (0.000–0.300) | 0.200 (0.000–0.500) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

新版三轮的系统记账内存均较低，中位数少 0.842 MiB，约 5.9%。驻留内存中位数少 0.394 MiB，但第三轮高 0.699 MiB。两个版本第三轮的 CPU 和中断唤醒读数都为零。样本较短，不能推断持续零开销或工具打开后的占用。

The new build had lower physical footprint in all three rounds. The median fell by 0.842 MiB, about 5.9%. Median RSS fell by 0.394 MiB, but was 0.699 MiB higher in round three. Both builds reported zero CPU and interrupt wakeups in that round. This short sample cannot establish sustained zero overhead or memory use after opening a tool.

**主屏查询 / Primary display query**

同一桌面，使用 `--main-display`。每款每轮测 20 次，均返回 1710 × 1107。表中列出中位数与第 95 百分位数，单位为毫秒。三轮中位数的中位数分别为 29.09 和 84.74 毫秒。查询前后 BetterDisplay 有一个可见普通窗口，排除空闲资源对比。

On the same desktop, all 20 timed calls per program per round with `--main-display` returned 1710 × 1107. Cells show the median and 95th percentile in milliseconds. The medians of the round medians were 29.09 and 84.74 ms. BetterDisplay had one visible standard window before and after the queries, so we excluded the idle comparison.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.11.1 | 34.08 / 54.18 | 29.09 / 37.44 | 28.58 / 34.83 |
| BetterDisplay 5.3.3 | 93.79 / 204.71 | 84.74 / 102.27 | 84.22 / 94.78 |

通用压缩包为 4,750,351 字节，增加 44 字节。以上两组数据仅适用于各自场景。系统负载不同，不跨组计算差值。

The universal ZIP was 4,750,351 bytes, up 44 bytes. Results apply only to each workload. System load varied, so we do not subtract numbers from separate sessions.

## MacBento 0.11.0 合盖与主屏查询 / Lid monitoring and primary display queries

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.11.0 (`28c82bd`) · MacBento 0.10.0 (`0fd1fd1`) · BetterDisplay 5.3.3

**主屏查询 / Primary display query**

铰链为 0°，仅内屏在线并保持唤醒。两边使用 `--main-display`。每款每轮测 20 次，结果均为 1710 × 1107。表中列出中位数和第 95 百分位数，单位为毫秒。

The hinge read 0° and only the built-in panel was online and awake. Both apps used `--main-display`. All 20 timed calls per app per round returned 1710 × 1107. Each cell reports the median and 95th percentile in milliseconds.

| 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---:|---:|---:|
| MacBento 0.11.0 | 28.63 / 33.57 | 27.27 / 32.69 | 27.34 / 31.53 |
| BetterDisplay 5.3.3 | 83.25 / 89.36 | 82.31 / 87.42 | 84.92 / 92.38 |

三轮中位数的中位数分别为 27.34 和 83.25 毫秒。MacBento 在此项查询中用时少 67.16%。测试不含界面交互和实际切换分辨率。查询前后 BetterDisplay 有一个可见普通窗口，故未将它纳入空闲测试。

The medians of the round medians were 27.34 and 83.25 ms. MacBento took 67.16% less time for this query. The test excludes GUI interaction and mode switching. BetterDisplay had one visible standard window before and after the queries, so it was excluded from idle testing.

**合盖时菜单栏空闲 / Menu bar idle with lid closed**

两版 MacBento 使用独立标识和临时签名。仅启用菜单栏和模拟合盖，未选无外屏睡眠。铰链为 0°，仅内屏在线并保持唤醒。等待 30 秒后同步采样三轮。每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数与范围。

Each MacBento build had its own bundle identifier and ad hoc signature. Both launched with `-MenuBarOnly YES -simulateClosedLid YES -sleepDisplayOnLidClose NO`. The hinge read 0° with only the internal panel online and awake. After 30 seconds, we sampled both processes at 1 Hz for three 20-second rounds. Both had zero standard windows at all boundaries. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.11.0 | MacBento 0.10.0 |
|---|---:|---:|
| CPU (%) | 0.056 (0.042–0.082) | 0.105 (0.102–0.131) |
| 系统记账内存 / Physical footprint (MiB) | 14.154 (14.128–14.159) | 14.173 (14.173–14.173) |
| 驻留内存 / RSS (MiB) | 48.580 (47.725–48.606) | 48.394 (47.673–48.406) |
| 中断唤醒 / Interrupt wakeups per second | 0.350 (0.350–0.600) | 1.600 (1.500–1.750) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

本次 CPU 从 0.105% 降至 0.056%，中断唤醒从每秒 1.600 次降至 0.350 次。系统记账内存少 0.019 MiB，驻留内存多 0.186 MiB。两项内存差异很小，未证明整体节省内存。两版各轮磁盘读写均为零。未测外接屏工作负载、总耗电或长期运行。

CPU use fell from 0.105% to 0.056% and interrupt wakeups from 1.600 to 0.350 per second in this run. Physical footprint was 0.019 MiB lower and RSS 0.186 MiB higher. These small differences do not establish an overall memory saving. Both processes recorded zero disk reads and writes in each round. External monitors, total energy use and long sessions remain unmeasured.

通用压缩包从 4,583,096 字节增至 4,750,307 字节，增加 3.65%。统计包含两种架构的可执行文件。

The universal ZIP grew 3.65% from 4,583,096 to 4,750,307 bytes. Both archives include executables for both architectures.

## MacBento 0.10.0 包体积与开销 / Package size and runtime costs

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.10.0 (`0fd1fd1`) · MacBento 0.9.1 (`b2865fe`) · BetterDisplay 5.3.3

**通用压缩包 / Universal ZIP**

两版均包含 Apple 芯片和 Intel 可执行文件。0.9.1 的 ZIP 为 6,293,545 字节。0.10.0 为 4,583,096 字节，减少 27.18%。两版均通过摘要与双架构签名校验。该差值包括代码变化及精简发布副本符号的效果，不代表内存节省。

Both archives contain Apple silicon and Intel executables. The ZIP shrank 27.18% from 6,293,545 bytes to 4,583,096 bytes. Both passed checksum and signature checks for both architectures. This difference includes code changes and distribution symbol stripping. It does not measure memory savings.

**主屏查询 / Primary display query**

合盖，仅内屏在线且保持唤醒。所有调用都返回 1710 × 1107。A 组对照旧版，B 组对照 BetterDisplay。两组均用 `--main-display`。每款每轮计时 20 次。表中列出三轮各自的中位数与 P95，单位为毫秒。整机负载随时间变化，仅比较同一组。

The lid was closed and only the built-in panel was online and awake. Every call returned 1710 × 1107. Pair A used a previous build and pair B used BetterDisplay. Both used `--main-display` with 20 timed calls per program per round. Each cell reports the median and 95th percentile in milliseconds. System load varied. Compare within each pair only.

| 组 / Pair | 应用 / App | 1 · median / P95 | 2 · median / P95 | 3 · median / P95 |
|---|---|---:|---:|---:|
| A | MacBento 0.10.0 | 47.45 / 53.17 | 42.00 / 50.21 | 43.08 / 49.26 |
| A | MacBento 0.9.1 | 67.86 / 85.23 | 64.25 / 77.90 | 64.40 / 73.81 |
| B | MacBento 0.10.0 | 53.23 / 128.05 | 58.80 / 85.20 | 49.21 / 57.74 |
| B | BetterDisplay 5.3.3 | 162.59 / 263.53 | 166.64 / 200.44 | 149.49 / 167.04 |

A 组三轮中位数的中位数为 43.08 和 64.40 毫秒。B 组为 53.23 和 162.59 毫秒。B 组开始时，BetterDisplay 有一个可见普通窗口。在随后三轮资源采样的各个边界，该窗口仍可见。两款应用窗口状态不同，排除这组空闲对比。

The medians of the round medians were 43.08 and 64.40 ms for A, then 53.23 and 162.59 ms for B. BetterDisplay had one visible standard window at the start of B and at each boundary of three subsequent resource samples. Window visibility differed, so the idle comparison with BetterDisplay was excluded.

**菜单栏空闲 / Idle menu bar**

每版使用独立应用标识和临时签名。只启动菜单栏，关闭模拟合盖，不打开工具。等待 30 秒后同步采样三轮。每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

Each build used a separate bundle ID and ad hoc signature. Both launched in menu-only mode with hinge monitoring off and no tools open. After a 30-second wait, the processes were sampled simultaneously at 1 Hz for three 20-second rounds. Both had zero standard windows at all boundaries. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.10.0 | MacBento 0.9.1 |
|---|---:|---:|
| CPU (%) | 0.026 (0.025–0.049) | 0.027 (0.026–0.046) |
| 系统记账内存 / Physical footprint (MiB) | 13.332 (13.242–13.423) | 13.981 (13.925–14.001) |
| 驻留内存 / RSS (MiB) | 47.238 (38.301–59.266) | 47.419 (38.283–61.344) |
| 中断唤醒 / Interrupt wakeups per second | 0.150 (0.100–0.250) | 0.150 (0.100–0.200) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

另取已启用模拟合盖、未勾选无外屏睡眠的 0.10.0 会话。以同样间隔采样三轮，起止均无普通窗口。CPU 为 0.130 (0.063–0.139)%，记账内存为 14.267 (14.267–14.275) MiB，驻留内存为 18.763 (18.641–18.778) MiB，中断唤醒为每秒 1.500 (1.349–1.599) 次。两次测量的偏好和运行时长不同，不能相减得出铰链监测的开销。

A separate 0.10.0 session had hinge monitoring enabled and display sleep without a monitor unchecked. It used the same sampling intervals and had no standard window at any boundary. CPU was 0.130 (0.063–0.139)%, physical footprint 14.267 (14.267–14.275) MiB, RSS 18.763 (18.641–18.778) MiB and interrupt wakeups 1.500 (1.349–1.599) per second. Preferences and session ages differed. Subtracting these samples would not isolate the cost of hinge monitoring.

## 活动监控与菜单栏启动 / Activity and menu-only launch

2026-12-13 · Apple M4 · macOS 27.0 · Universal Release · 0.8.0 (`b649156`) · 0.9.0 (`eeb4323`) · 0.9.1 (`b2865fe`)

A 组比较加入活动监控前后的版本。B 组检查 0.9.1 推迟读取桌面后的开销。每组都重新启动一份 0.8.0 作为对照。只比较同组数据，整机负载随时间波动。

Pair A compares versions before and after adding Activity. Pair B tests deferred desktop discovery in 0.9.1. Each pair starts a fresh 0.8.0 baseline. System load varied, so compare only rows in the same pair.

每份副本使用独立应用标识和临时签名。用 `-MenuBarOnly YES -simulateClosedLid NO` 启动。无已存的虚拟屏、全局快捷键或布局保护。未打开菜单或工具。等 30 秒后同时采样三轮。每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数，括号内为最小值和最大值。

Each ad hoc signed copy had a unique bundle ID and started with `-MenuBarOnly YES -simulateClosedLid NO`. The copies had no saved virtual displays, global shortcuts or layout protection. Menus and tools stayed closed. Both processes idled for 30 seconds before three simultaneous 20-second rounds sampled at 1 Hz. Neither had a standard window at the start or end of any round. Cells show the median of the round means, with the minimum and maximum in parentheses.

| 组 / Pair | 版本 / Version | CPU (%) | 系统记账内存 / Footprint (MiB) | 驻留内存 / RSS (MiB) |
|---|---|---:|---:|---:|
| A | 0.9.0 | 0.063 (0.051–0.108) | 15.077 (15.050–15.083) | 20.438 (18.026–20.475) |
| A | 0.8.0 | 0.062 (0.047–0.109) | 14.874 (14.861–14.877) | 20.358 (17.942–20.461) |
| B | 0.9.1 | 0.061 (0.011–0.087) | 14.595 (14.572–14.597) | 14.614 (14.571–18.080) |
| B | 0.8.0 | 0.097 (0.012–0.145) | 14.646 (14.639–14.682) | 15.323 (14.719–18.391) |

A 组的记账内存差值为 +0.203 MiB。B 组的记账内存差值为 −0.051 MiB，驻留内存差值为 −0.709 MiB。差值均以同组的 0.8.0 为基准。此测试只覆盖首次操作前的空闲阶段。开启模拟合盖时，应用在启动时读取桌面。未测该模式或活动监控打开时的增量。

Relative to the paired 0.8.0 process, footprint changed by +0.203 MiB in A. In B, footprint changed by −0.051 MiB and RSS by −0.709 MiB. This test covers idle time before first use. Hinge monitoring loads the desktop at launch. These results exclude that mode and the cost of viewing Activity.

## 双屏环境下的 MacBento 和 BetterDisplay / Two-display comparison

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.9.1 universal Release (`b2865fe`) · BetterDisplay 5.3.3 · `resolution.swift` (`6c61ccd`)

### 主屏查询 / Primary display query

单屏脚本检测到两块活动屏幕，未输出计时结果。保持原有布局，用 `--main-display` 测试。两款应用均返回 1710 × 1107。每轮各计时 20 次。三轮中位数的中位数分别为 98.74 和 178.55 毫秒。整机负载高且波动大。只比较同一轮的主屏查询。

The default test detected two active displays and produced no timings. The layout stayed unchanged. With `--main-display`, both applications returned 1710 × 1107 in each run, with 20 timed calls per app per run. The medians of the three run medians were 98.74 and 178.55 ms respectively. System load was high and variable. Compare only the paired primary display queries.

| 轮 / Run | MacBento 中位数 / Median (ms) | P95 (ms) | 范围 / Range (ms) | BetterDisplay 中位数 / Median (ms) | P95 (ms) | 范围 / Range (ms) |
|---|---:|---:|---:|---:|---:|---:|
| 1 | 104.12 | 183.86 | 82.90–403.11 | 191.90 | 261.99 | 166.21–477.55 |
| 2 | 98.74 | 404.62 | 76.09–406.53 | 178.55 | 477.65 | 145.75–598.54 |
| 3 | 97.73 | 169.89 | 81.50–274.65 | 165.18 | 250.69 | 140.41–257.55 |

### 菜单栏空闲 / Idle menu bar

MacBento 使用独立标识的临时签名副本。只开菜单栏，关闭模拟合盖，未打开任何工具。BetterDisplay 保留原会话和设置。等待 30 秒后，同时采样三轮。每轮 20 秒，每秒一次。各轮起止均未检测到普通窗口。表中列出三轮均值的中位数和范围。

MacBento used a fresh ad hoc signed copy with a unique bundle ID, menu-only launch, no hinge monitoring and no tools open. BetterDisplay kept its existing session and settings. Both processes were sampled simultaneously at 1 Hz for three 20-second rounds after 30 seconds of idle time. Neither had a standard window at the start or end of any round. Cells show the median and range of the round means.

| 指标 / Metric | MacBento 0.9.1 | BetterDisplay 5.3.3 |
|---|---:|---:|
| CPU (%) | 0.018 (0.000–0.040) | 3.109 (2.233–4.990) |
| 系统记账内存 / Physical footprint (MiB) | 14.720 (14.718–14.720) | 111.440 (111.422–111.457) |
| 驻留内存 / RSS (MiB) | 35.173 (34.554–38.333) | 29.840 (26.339–31.296) |
| 中断唤醒 / Interrupt wakeups per second | 0.100 (0.000–0.300) | 4.150 (3.598–5.097) |
| 退出空闲 / Package idle wakeups per second | 0.000 (0.000–0.000) | 0.000 (0.000–0.000) |

MacBento 的记账内存低 96.720 MiB，驻留内存高 5.333 MiB。共享页计入驻留内存。两款应用的设置、运行时长和后台功能不同。此处未测窗口交互、串流或能耗。

MacBento had a 96.720 MiB lower physical footprint and 5.333 MiB higher RSS. RSS includes shared pages. Settings, session ages and background features differed. These samples exclude window interactions, streaming and energy use.

## MacBento 0.8.0 本机样本 / Local measurements

2026-12-13 · Apple M4 · macOS 27.0 · MacBento 0.8.0 universal Release (`b649156`) · BetterDisplay 5.3.3

开盖，仅内屏在线。两边均返回 1710 × 1107。交替预热后每轮各测 20 次。三轮中位数的中位数分别为 27.59 和 81.44 毫秒。该结果只比较分辨率查询。

The lid was open with only the internal display online. Both apps returned 1710 × 1107. Each round included 20 timed calls per app after alternating warm-ups. The medians of the three round medians were 27.59 and 81.44 ms. These measurements cover the resolution query alone.

| 轮 / Run | MacBento 中位数 / Median (ms) | P95 (ms) | BetterDisplay 中位数 / Median (ms) | P95 (ms) |
|---|---:|---:|---:|---:|
| 1 | 27.59 | 31.73 | 81.41 | 94.44 |
| 2 | 30.60 | 44.20 | 91.51 | 114.10 |
| 3 | 27.45 | 36.48 | 81.44 | 120.17 |

资源测试另用一份临时签名的应用副本。它使用独立应用标识，从菜单栏启动，关闭模拟合盖。BetterDisplay 保持现有会话。两边会话时长和设置不同。旧版进程按路径排除。等待 30 秒后，第一轮 20 秒两端都没有普通窗口。后两轮出现 BetterDisplay 窗口，排除这两轮。单轮样本不能代表稳定空闲占用。

Resource sampling used a separate ad hoc signed copy with a unique bundle ID, menu-only launch and lid monitoring off. BetterDisplay kept its existing session. Session ages and settings differed. Older builds were excluded by path. After a 30-second wait, neither app had standard windows at either boundary of the first 20-second round. The next two rounds were excluded because a BetterDisplay window appeared. One round cannot establish steady idle usage.

| 首轮均值 / First-round means | MacBento | BetterDisplay |
|---|---:|---:|
| CPU (%) | 0.116 | 0.571 |
| 系统记账内存 / Physical footprint (MiB) | 13.981 | 110.111 |
| 驻留内存 / RSS (MiB) | 26.923 | 25.532 |

该轮 MacBento 驻留内存高 1.391 MiB。两种内存统计口径不同。

MacBento RSS was 1.391 MiB higher in this round. The two memory metrics count different sets of pages.

## MacBento 0.5.0 本机样本 / Local measurements

2026-12-12 · Apple M4 · macOS 27.0 · MacBento 0.5.0 universal Release (d4a8551) · BetterDisplay 5.3.3

### 启用模拟合盖 / With hinge monitoring enabled

一台独立外接屏在线。桌面为 1920 × 1080，渲染 3840 × 2160，60 Hz。MacBento 开启模拟合盖，铰链读数为 0°。曾打开首页与内建屏页。关闭控制窗口后采样三轮，每轮 20 秒。两份旧版应用仍在后台，未计入本表。两款被测应用的运行时长和配置不同。表中列出三轮的中位数和范围。

One external display at 1920 × 1080, rendered at 3840 × 2160 and 60 Hz. MacBento monitored a closed lid at 0°. After visiting All Tools and the internal display page, the control window was closed. Three rounds of 20 seconds each followed. Two older builds ran separately and were excluded. App settings and session ages differed. Values show medians and ranges across rounds.

每轮首尾，两款应用的窗口数都为零。

Both applications reported zero windows at every round boundary.

| 指标 / Metric | MacBento | BetterDisplay |
|---|---:|---:|
| 平均 CPU / Mean CPU (%) | 0.137 (0.102–0.229) | 0.394 (0.318–0.604) |
| 平均驻留内存 / Mean RSS (MiB) | 25.564 (24.007–27.001) | 26.639 (25.009–26.943) |
| 采样峰值 / Max sampled RSS (MiB) | 27.781 (25.781–29.953) | 29.656 (27.391–33.625) |
| 平均内存占用 / Mean physical footprint (MiB) | 51.726 (51.722–51.735) | 114.783 (114.755–114.797) |
| 采样峰值 / Max sampled footprint (MiB) | 51.735 (51.735–51.751) | 114.814 (114.767–114.861) |
| 中断唤醒 / Interrupt wakeups (1/s) | 1.350 (1.300–1.500) | 2.350 (2.150–2.500) |
| 处理器退出空闲 / Package idle wakeups (1/s) | 0.150 (0.050–0.250) | 0.150 (0.150–0.450) |
| 磁盘读取 / Disk read (MiB) | 0.078 (0.000–0.461) | 0.734 (0.141–1.781) |
| 磁盘写入 / Disk written (MiB) | 0 | 0 |

### 分辨率查询 / Resolution query

每轮每款应用执行 20 次计时查询。输出均为 1920x1080。命令行耗时不含实际切换模式的时间。

Each round includes 20 timed calls per app, all returning 1920x1080. These timings exclude display changes.

| 轮次 / Round | MacBento 中位数 / Median (ms) | P95 (ms) | BetterDisplay 中位数 / Median (ms) | P95 (ms) |
|---|---:|---:|---:|
| 1 | 22.40 | 24.18 | 65.87 | 76.53 |
| 2 | 25.64 | 32.31 | 72.37 | 107.60 |
| 3 | 29.56 | 45.12 | 81.72 | 126.90 |

在这三轮里，MacBento 的平均 CPU 与系统记账内存中位数较低。处理器退出空闲与磁盘写入的中位数相同。第一轮 MacBento 的驻留内存略高。尚未对比持续串流、长时运行或实际耗电。

MacBento had lower median CPU usage and physical footprint across the three rounds. Median package idle wakeups and disk writes tied. MacBento's RSS was slightly higher in the first round. Continuous streaming, long sessions and energy consumption remain unmeasured.

## 0.4.0 本机样本 / Local measurements

2026-12-12 · Apple M4 · macOS 27.0 · OpenBetterDisplay 0.4.0 universal Release (`143cc74` app code) · BetterDisplay 5.3.3

一台外接屏在线，逻辑尺寸 1920 × 1080，渲染尺寸 3840 × 2160，60 Hz。用独立标识重新签名测试副本。去掉签名后，可执行文件与发布包逐字节相同。旧版实例仍在后台。采样脚本按路径选中测试副本。BetterDisplay 沿用原会话。设置和运行时长不同。

One external screen was online at 1920 × 1080 logical, 3840 × 2160 backing pixels and 60 Hz. A re-signed test copy used its own bundle ID. The executable matched the release byte for byte after stripping signatures from both copies. Older instances stayed in the background. Sampling selected the test copy by path. BetterDisplay kept its existing session. Settings and session ages differed.

### 弹窗改动前后 / Menu implementation comparison

两个版本都以仅菜单栏方式启动。0.4.0 默认关闭模拟合盖。两版使用的系统音频输出不同。各开关菜单三次，均未打开主窗口。等亮度、分辨率和音量控件出现。关闭后等待约 1.8 秒，再用 `vmmap -summary PID` 读取系统记账内存。三次在同一进程内连续进行。两版均在测试副本上测量。单位沿用 vmmap。

Both releases launched in menu-bar-only mode. Simulated lid closure was off in 0.4.0. System audio output devices differed. Open and close the popover three times per process without opening the main window. Wait for brightness, resolution and volume controls. About 1.8 seconds after closing, read physical footprint with `vmmap -summary PID`. Each version used one test process. Units follow vmmap.

| 版本 / Version | 第一次 / First | 第二次 / Second | 第三次 / Third | 中位数 / Median |
|---|---:|---:|---:|---:|
| 0.3.0 | 39.6M | 36.7M | 38.7M | 38.7M |
| 0.4.0 | 29.1M | 28.9M | 30.0M | 29.1M |

弹窗关闭后的中位数降低 24.8%。这组单点读数仅对比本项目两个版本。下表另用进程计数器连续采样。

Median footprint after menu dismissal fell 24.8% across these two versions of OpenBetterDisplay. These are single snapshots. The following table uses continuous process counters.

### 关闭内建屏窗口后 / After closing the built-in display window

在 0.4.0 中，从菜单打开内建屏页面，关闭窗口。空闲 30 秒后采样三轮。约两分钟后再测三轮。每轮 20 秒。两组都关闭了模拟合盖。每轮首尾，本应用窗口数为零。BetterDisplay 的窗口数在 0 和 1 之间变化，无法做同场景对比。下表只列本应用的中位数和范围。

In 0.4.0, open the built-in display page from the menu and close the window. Idle for 30 seconds, then sample three 20-second rounds. Repeat about two minutes later. Simulated lid closure stayed off. This app had no windows at any sample boundary. BetterDisplay's window count varied between zero and one, so the table lists medians and ranges for OpenBetterDisplay only.

| 指标 / Metric | 第一组 / First set | 第二组 / Second set |
|---|---:|---:|
| 平均 CPU / Mean CPU (%) | 0.141 (0.015–0.175) | 0.028 (0.015–0.038) |
| 平均驻留内存 / Mean RSS (MiB) | 67.807 (63.332–93.232) | 52.295 (51.656–52.435) |
| 采样峰值 / Max sampled RSS (MiB) | 93.188 (64.641–93.953) | 52.641 (51.891–52.812) |
| 平均内存占用 / Mean physical footprint (MiB) | 49.977 (49.955–49.994) | 46.800 (46.793–46.802) |
| 采样峰值 / Max sampled footprint (MiB) | 50.017 (50.001–50.032) | 46.845 (46.845–46.860) |
| 中断唤醒 / Interrupt wakeups (1/s) | 0.150 (0.100–0.150) | 0.100 (0.050–0.150) |
| 处理器退出空闲 / Package idle wakeups (1/s) | 0 | 0 |
| 磁盘读取 / Disk read (MiB) | 0.000 (0.000–0.238) | 0 |
| 磁盘写入 / Disk written (MiB) | 0 | 0 |

### 分辨率查询 / Resolution query

直接调用发布包。每款每轮测 20 次，输出均为 1920x1080。查询耗时不代表实际切换显示模式的耗时。

Using the release bundles, each app completed 20 timed calls per round, all returning 1920x1080. Query timing excludes the time to apply a display mode.

| 轮次 / Round | OpenBetterDisplay 中位数 / Median (ms) | P95 (ms) | BetterDisplay 中位数 / Median (ms) | P95 (ms) |
|---|---:|---:|---:|---:|
| 1 | 26.01 | 35.39 | 80.98 | 118.23 |
| 2 | 27.88 | 34.24 | 74.66 | 115.55 |
| 3 | 25.33 | 29.66 | 73.28 | 84.32 |

## 0.3.0 本机样本 / Local measurements

2026-12-12 · Apple M4 · macOS 27.0 · OpenBetterDisplay 0.3.0 arm64 Release (`0f69c5a`) · BetterDisplay 5.3.3

仅外接屏在线。逻辑尺寸 1920 × 1080，渲染尺寸 3840 × 2160，60 Hz。使用独立的应用标识和设置启动新版。两份旧版仍在运行。按程序包路径排除旧版。移除签名后，测试副本与发布版的可执行文件逐字节一致。

Only the external display was online at 1920 × 1080 logical, 3840 × 2160 backing pixels and 60 Hz. The test copy ran with a separate bundle ID and preferences. Two older builds remained open and were excluded by path. The test and release executables matched byte for byte after removing signatures.

### 分辨率查询 / Resolution query

每款每轮测 20 次，三轮均返回 1920x1080。三轮中位数的中位数分别为 28.41 和 76.99 毫秒。

All three rounds returned 1920x1080 for 20 timed calls per app per round. The medians of the three round medians were 28.41 and 76.99 ms.

| 轮次 / Round | OpenBetterDisplay 中位数 / Median (ms) | P95 (ms) | BetterDisplay 中位数 / Median (ms) | P95 (ms) |
|---|---:|---:|---:|---:|
| 1 | 28.41 | 34.95 | 76.99 | 90.81 |
| 2 | 27.12 | 30.06 | 76.72 | 79.39 |
| 3 | 28.67 | 45.59 | 79.71 | 164.42 |

### 菜单栏空闲 / Menu bar idle

第一组在新版首次打开菜单和窗口前采样。第二组在访问内建屏、快捷键和虚拟屏等页面并关闭窗口后采样。对照应用沿用原会话。两款应用的设置、已用功能和运行时长不同。

The first set preceded any interaction with the new app. The second followed visits to the built-in display, shortcuts and virtual display views and closing the window. BetterDisplay kept its existing session. Settings, prior use and session age differed.

每组先空闲 30 秒。下表列出三轮各 20 秒的中位数和范围。每轮首尾核实双方都没有窗口。另一次采样中，对照应用出现窗口，整组排除。

Each set followed a 30-second idle period. The table shows medians and ranges across three 20-second rounds. Both window counts were zero at each round boundary. A separate set with an open BetterDisplay window was excluded.

| 指标 / Metric | 首次打开前 / Before use | 同期对照 / BetterDisplay | 关闭后 / After closing | 同期对照 / BetterDisplay |
|---|---:|---:|---:|---:|
| 平均 CPU / Mean CPU (%) | 0.001 (0.000–0.001) | 0.273 (0.272–0.298) | 0.007 (0.005–0.007) | 0.307 (0.280–0.319) |
| 平均驻留内存 / Mean RSS (MiB) | 29.766 (29.551–29.812) | 37.524 (36.934–37.603) | 46.463 (46.078–54.632) | 39.697 (38.755–40.583) |
| 采样峰值 / Max sampled RSS (MiB) | 29.812 (29.766–30.047) | 37.625 (37.547–38.109) | 46.609 (46.328–60.828) | 40.109 (39.719–40.719) |
| 平均内存占用 / Mean physical footprint (MiB) | 15.282 (15.282–15.289) | 106.986 (106.986–106.986) | 68.079 (68.076–68.102) | 106.995 (106.986–107.016) |
| 采样峰值 / Max sampled footprint (MiB) | 15.282 (15.282–15.298) | 106.986 (106.986–106.986) | 68.142 (68.079–68.314) | 107.033 (106.986–107.142) |
| 中断唤醒 / Interrupt wakeups (1/s) | 0.050 (0.050–0.050) | 2.000 (1.999–2.000) | 0.050 (0.000–0.250) | 2.600 (2.200–3.099) |
| 处理器退出空闲 / Package idle wakeups (1/s) | 0.000 (0.000–0.050) | 0.200 (0.050–0.600) | 0 | 0.150 (0.050–0.650) |
| 磁盘读取 / Disk read (MiB) | 0 | 0.000 (0.000–0.578) | 0 | 0.172 (0.016–0.516) |
| 磁盘写入 / Disk written (MiB) | 0 | 0 | 0 | 0 |

关闭窗口后，新版的系统记账内存低 38.916 MiB，驻留内存高 6.766 MiB。数据仅覆盖这台机器上的两种空闲状态和一种命令行查询。尚未测量同负载串流、交互延迟、耗电或长时间运行。

After closing the window, OpenBetterDisplay used 38.916 MiB less physical footprint and 6.766 MiB more RSS. Results cover two idle states and one CLI query on this Mac. Matched streaming, interaction latency, energy use and long sessions remain unmeasured.

## 0.2.0 本机样本 / Local measurements

2026-12-12 · Apple M4 · macOS 27.0 · OpenBetterDisplay 0.2.0 universal Release (`85cea91` app code) · BetterDisplay 5.3.3

外接屏 1920 × 1080，渲染尺寸 3840 × 2160，60 Hz。内建屏离线。直接调用通用包执行 20 次查询，均返回 1920x1080。

One external display at 1920 × 1080 logical, 3840 × 2160 backing pixels, 60 Hz. The built-in panel was offline. The universal app and the reference each returned 1920x1080 for all 20 timed queries.

| 查询延迟 / Query latency | OpenBetterDisplay | BetterDisplay |
|---|---:|---:|
| 中位数 / Median (ms) | 24.33 | 69.32 |
| P95 (ms) | 34.67 | 79.84 |
| 范围 / Range (ms) | 21.22–34.77 | 65.14–84.00 |

改用 `MACBENTO_APP` 指定相同的程序包复测，各 20 次。中位数分别为 25.37 和 81.82 毫秒，P95 为 33.57 和 97.96 毫秒。

A second run selected the same bundle with `MACBENTO_APP`. Over 20 queries each, median latency was 25.37 and 81.82 ms, with P95 of 33.57 and 97.96 ms respectively.

### 常驻开销 / Idle process costs

以下两列均是 OpenBetterDisplay。测试副本使用独立的应用标识和偏好设置。旧版本继续运行，按程序包路径排除。每种场景静置 30 秒后采样三轮，每轮 20 秒。报告三轮均值的中位数和范围。两款应用的窗口数在采样期间不一致，因此只列本应用的数据。

Both columns cover OpenBetterDisplay. A separate bundle identifier isolated test preferences. An older copy remained running and was excluded by path. Each scenario used 30 seconds of settling time and three 20-second runs. Values are the median and range of per-run means. The reference app's window count varied, so its process figures are excluded.

| 主进程 / Main process | 仅菜单栏启动，未打开界面 / Menu only, before first use | 浏览各面板后关闭窗口 / Closed after visiting panels |
|---|---:|---:|
| CPU (%) | 0.001 (0–0.026) | 0.013 (0–0.023) |
| 系统记账内存 / Physical footprint (MiB) | 16.560 (16.500–16.564) | 66.067 (66.058–66.079) |
| 驻留内存 / RSS (MiB) | 65.262 (63.500–73.801) | 84.321 (72.406–128.572) |

“快捷键与启动”中可开启“启动时只显示菜单栏图标”。常用面板在首次打开时加载。关闭窗口后，进程仍保留部分内存。下表的旧版空闲样本来自另一轮测试。

Enable menu-bar-only launch under Shortcuts. Views load on first use. The process retains some memory after closing a window. Earlier idle measurements below come from a different run.

## 0.1.0 历史样本 / Earlier measurements

2026-12-12 · Apple M4 · macOS 27.0 · OpenBetterDisplay 0.1.0 arm64 Release (`c0db188`) · BetterDisplay 5.3.3

单屏，逻辑尺寸 1920 × 1080，渲染尺寸 3840 × 2160，60 Hz。两个程序同时运行。两款程序的运行时长和设置不同。未强行重启用户正在使用的程序。

One display at 1920 × 1080 logical, 3840 × 2160 backing pixels, 60 Hz. Both apps ran concurrently. Session ages and settings differed. The existing application session was left running.

| 查询延迟 / Query latency | OpenBetterDisplay | BetterDisplay |
|---|---:|---:|
| 中位数 / Median (ms) | 25.18 | 80.82 |
| P95 (ms) | 31.12 | 89.55 |
| 范围 / Range (ms) | 22.20–31.26 | 67.88–98.37 |

两边各执行 20 次相同命令，结果均为 1920x1080。此测试不测图形界面响应或实际切换模式的速度。

Each app completed 20 measured queries returning 1920x1080. This benchmark excludes GUI latency and time to apply a display mode.

### 菜单栏空闲 / Menu bar idle

每轮开始和结束时均确认两边窗口数为零。空闲 30 秒后同步采样三轮，每轮 20 秒。表格给出三轮中位数，括号为最小值和最大值。

Both apps had zero windows at each round boundary. Measurements started after 30 idle seconds. Each column shows the median over three 20-second runs with the range in parentheses.

| 主进程 / Main process | OpenBetterDisplay | BetterDisplay |
|---|---:|---:|
| 平均 CPU / Mean CPU (%) | 0.016 (0–0.024) | 0.350 (0.301–0.556) |
| 平均系统记账内存 / Mean physical footprint (MiB) | 60.903 (60.876–60.941) | 101.611 (101.611–101.611) |
| 峰值系统记账内存 / Peak sampled footprint (MiB) | 60.939 (60.876–60.954) | 101.611 (101.611–101.611) |
| 平均驻留内存 / Mean RSS (MiB) | 48.872 (48.812–50.690) | 40.659 (40.297–40.905) |
| 峰值驻留内存 / Peak sampled RSS (MiB) | 48.984 (48.812–51.922) | 41.500 (40.297–41.703) |
| 中断唤醒 / Interrupt wakeups per second | 0 (0–0.150) | 2.050 (1.950–2.200) |
| 退出空闲 / Package idle wakeups per second | 0 (0–0.050) | 0.650 (0.350–0.850) |
| 每轮磁盘读写 / Disk reads and writes per run (MiB) | 0 / 0 | 0 / 0 |

本次 OpenBetterDisplay 系统记账内存较低，驻留内存高 8.213 MiB。两者统计范围不同。功能覆盖、后台服务与配置不完全相同，未测试同负载串流、能耗或长时稳定性。

OpenBetterDisplay had a lower physical footprint and 8.213 MiB higher RSS in this run. These metrics count different sets of pages. Features, background services and configuration differ. Matched streaming, power consumption and long-duration stability remain untested.
