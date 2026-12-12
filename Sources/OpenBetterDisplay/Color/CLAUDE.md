# Color/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

ColorController.swift: 离线时清理会话。按屏持有遮罩和原始曲线。试用新配置限时 15 秒，超时或退出按设备 UUID 撤回。
ToneCurve.swift: 用原始校色曲线合成相对色温、对比度、伽马和通道增益，隔离 CoreGraphics 读写。
DisplayProfile.swift: 从 ColorSync 筛选已安装的 RGB 显示配置。撤回前解析路径别名，保留用户另选的配置。
RetouchProfile.swift: 复用串流的 StreamCube。以矩阵 RGB 配置为基准生成 ICC 双向查找表，ColorSync 离线验证。
SystemColor.swift: 按运行时签名串行读写系统夜览和原彩显示。无法读取时返回未知，写后重新读取。
SystemColorSection.swift: 原生控件独立于分组。按需刷新可用选项，不轮询系统设置。
ColorPanel.swift: 分组调节单个通道，区分临时调节、全局系统设置与持久配置。仅向用户指定的新文件导出 ICC，单独选择是否试用。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
