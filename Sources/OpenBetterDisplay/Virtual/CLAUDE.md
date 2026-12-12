# Virtual/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

- VirtualProfile.swift 以整数步长生成同宽高比模式，合并自定尺寸和刷新率。旧配置仍使用单模式。
- VirtualStore.swift 允许注入独立配置域，持久保存模式和序列号。按用户选择在启动时重建连接。连接释放后仍可编辑配置。
- VirtualPanel.swift 显示每台虚拟屏的连接和模式数，协调离线编辑、连接与删除。
- VirtualEditor.swift 用比例预设和原生输入框编辑首选与自定模式，预览同宽高比序列。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
