# Color/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

ColorController.swift: 主线程按屏持有调光遮罩和原始曲线，退出时只还原临时调节。
ToneCurve.swift: 用原始校色曲线合成相对色温、对比度、伽马和通道增益，隔离 CoreGraphics 读写。
DisplayProfile.swift: 从 ColorSync 筛选已安装的 RGB 显示配置，按设备读取、切换和恢复。
ColorPanel.swift: 分开呈现临时调节和持久配置，后者提供撤回入口。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
