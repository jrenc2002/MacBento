# Benchmarks/
> L2 | 父级: [项目地图](../CLAUDE.md)

- compare.swift 按 MACBENTO_APP 路径选择主进程。同步采样 BetterDisplay 或 MACBENTO_BASELINE 指定的旧版进程，缺失值不计为零。
- modes.swift 使用 640 档合成模式验证六类搜索结果与顺序，分开记录预热和计时后的本进程记账内存。
- snapshot.swift 在同一版内交替测量主屏模式快照。单次命令和已建连的 MCP 会话逐字节比对，单列建连与首读。
- resolution.swift 对照 BetterDisplay 或 MACBENTO_BASELINE 指定的旧版。交替查询单屏或主屏。--mode-list 逐行验证编号和主屏尺寸，逐字节比较两版列表。--json 仅调用 MacBento。默认对照文本与 JSON，指定旧版时逐字节核对两版全部 JSON。
- activity.swift 独立编入活动监控采样代码。默认模拟十轮页面显示与隐藏。可传入 1 至 600 轮长测。检查快照清空，仅报告进程数和自身记账内存。
- launcher.swift 用固定文本验证普通搜索、计算和时间换算。一万次逐条核对，只采样自身记账内存。
- process.swift 向 ProcessMeter 注入五组模拟读数。校验行数和抽样值，测量采样耗时与自身内存变化。
- detail.swift 只选本进程和一个管道子进程。一万次读取后反查亲属并拒绝错配的启动时刻。按四个时点报告记账内存。
- images.swift 用仓库示例图测量单张与二十张导出的时间和进程记账内存。传入 --palette 则改测串行取色，核对预览、中心像素和主色。只写临时目录。
- audio.c 离线合成立体声输入，校验逐块输出。只测 AudioDSP 的渲染耗时和预算占比。
- README.md 规定同场景对比步骤、指标口径和结论边界，列出近期数据和独立采样方法。
- History21.md 保留 0.21.0 至 0.23.0 的主屏查询、空闲占用和活动监控开关数据。
- History18.md 保存 0.18.0 至 0.20.0 的原始测量与测试条件。复现入口指向当前说明。
- History.md 保存 0.1.0 至 0.17.0 各版测试及双屏场景。原始数据与当时的功能限制一同保留。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
