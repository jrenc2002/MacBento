# OpenBetterDisplayTests/
> L2 | 父级: [Tests](../CLAUDE.md)

- DisplayModeTests.swift 验证分辨率分组、刷新率和当前项保留。
- GroupTests.swift 验证组成员、调节来源、连接条件、旧版迁移及界面尺寸匹配。

- StreamingTests.swift 验证窗口组、共享采集、裁剪、像素映射、对齐、穿透恢复与色表。

- HardwareTests.swift 验证自动亮度、尼特读数、离线报错、控制报文与设备匹配。

- AudioTests.swift 验证声音属性与音量边界。

- LayoutTests.swift 验证吸附、布局保护、试用和热插拔。

- ColorTests.swift 验证夜览时段、临时调光、曲线、ICC 变换和撤回识别。

- VirtualTests.swift 验证虚拟屏配置、关联条件、手动接管和断开。
- LiveVirtualTests.swift 仅在显式启用后创建临时虚拟屏，驱动 AppKit 事件，核对模式切换、还原和断开后的读数。

- DiagnosticsTests.swift 验证 CTA 音频、色彩、两份 EDID 差异与覆盖导出。

- ShortcutTests.swift 验证内建屏选取、背光连按、按键组合与冲突规则。

- AdvancedTests.swift 检查实体与虚拟屏判据、内建屏恢复条件、断开保护、确认时限和信号格式。

- NetworkTests.swift 验证私网地址和协议请求。

- CommandTests.swift 验证失效编号、内建屏离线查询、系统色彩、亮度单位、设备选择和本地 MCP 只读边界。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
