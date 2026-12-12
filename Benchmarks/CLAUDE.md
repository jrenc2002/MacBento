# Benchmarks/
> L2 | 父级: [项目地图](../CLAUDE.md)

- compare.swift 按 MACBENTO_APP 路径选择主进程。同步采样 BetterDisplay 或 MACBENTO_BASELINE 指定的旧版进程，缺失值不计为零。
- resolution.swift 对指定程序包交替执行相同的分辨率查询，验证输出后计算耗时分布。
- audio.c 离线合成立体声输入，校验逐块输出。只测 AudioDSP 的渲染耗时和预算占比。
- README.md 规定同场景对比步骤、指标口径和结论边界。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
