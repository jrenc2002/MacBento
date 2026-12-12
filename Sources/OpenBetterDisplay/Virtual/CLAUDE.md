# Virtual/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

- VirtualProfile.swift 以整数步长生成同比例模式。VirtualLink 按设备 UUID 判断任一或全部关联屏在线。旧配置默认不关联。
- VirtualStore.swift 复用 Workspace 的屏幕快照与 AdvancedDisplayAPI 的外接屏识别。条件失效只释放自动连接。手动断开或创建失败后，等待下一次条件成立。
- VirtualPanel.swift 展示关联成员、在线数量与连接来源，支持将自动连接转为手动连接。
- VirtualEditor.swift 用本地草稿编辑比例预设、自定模式和关联设备。保留离线成员。关联条件优先于启动偏好。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
