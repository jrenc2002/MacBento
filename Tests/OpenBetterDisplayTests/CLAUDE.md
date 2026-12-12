# OpenBetterDisplayTests/
> L2 | 父级: [Tests](../CLAUDE.md)

- DisplayModeTests.swift 验证分辨率分组、刷新率和当前项保留。
- MenuTests.swift 用离屏 AppKit 控件验证断开选屏、弹窗对齐和背光读数缺失时的状态。
- GroupTests.swift 验证组成员、调节来源、连接条件、旧版迁移及界面尺寸匹配。

- StreamingTests.swift 验证窗口组、选区与像素映射、浮窗恢复、色表叠加和滤镜旁路。

- HardwareTests.swift 验证自动亮度、尼特读数、离线报错、控制报文与设备匹配。

- AudioTests.swift 验证声音属性与音量边界。

- LayoutTests.swift 验证吸附、布局保护、试用和热插拔。

- ColorTests.swift 核对五个独立的色彩收藏位、暂停调色、夜览、曲线、ICC 变换和撤回条件。

- VirtualTests.swift 验证英寸与像素密度换算、同比例范围、横竖切换、关联条件与手动接管。
- LiveVirtualTests.swift 仅在显式启用后创建临时虚拟屏，驱动 AppKit 事件，核对模式切换、还原和断开后的读数。

- DiagnosticsTests.swift 验证 CTA 音频、色彩、两份 EDID 差异与覆盖导出。

- ShortcutTests.swift 验证内建屏选取、背光连按、按键组合与冲突规则。

- AdvancedTests.swift 验证内建屏摄像头区域配对、设备类型、重连条件、断开保护和信号格式。

- NetworkTests.swift 验证私网地址和协议请求。

- CommandTests.swift 验证多条件交集、内建屏离线、量程换算、色彩查询与本地 MCP 只读边界。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
