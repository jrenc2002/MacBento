# Groups/
> L2 | 父级: [MacBento](../CLAUDE.md)

- DisplayGroup.swift 用设备 UUID 计算来源和目标，兼容旧亮度组。按物理宽度匹配逻辑尺寸。
- GroupControls.swift 单屏操作分发给直接目标，向硬件队列传入预期 UUID。全部屏幕分别调节时跳过二次分发。隔离单屏错误和正在试用的色彩配置。
- GroupsPanel.swift 在本地草稿中设置成员和同步条件，按需试用不同屏幕的相近字号。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
