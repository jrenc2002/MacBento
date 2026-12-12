# Hardware/
> L2 | 父级: [MacBento](../CLAUDE.md)

AppleBacklight.swift: 运行时检查 DisplayServices。自动亮度按设备确认读写。只读报告不从滑块推算尼特。
CombinedBrightness.swift: 按[组合亮度](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/image-adjustments/)切换点换算硬件和软件分量。读取时只对硬件容许半档误差。
BacklightSample.swift: 按屏幕 UUID 记住组合选项。菜单仅读取有效存档，不为未启用的组合亮度探测硬件。组合亮度与系统快捷指令共用半档容差、写入后读回和身份核验。
DDC.swift: 校验地址、长度、控制码和校验和。任意控制码只允许查询，写入限定在已知功能。
DDCCapabilities.swift: 按偏移拼接能力字符串。仅从 VCP 的 60 子项提取输入源，保留设备声明原文。
MonitorConnection.swift: 按硬件标识唯一匹配显示通道和系统端口 EDID。封装 Apple 芯片与 Intel 的总线差异。
DisplayHardware.swift: 在串行队列中核实在线状态与指定身份。切换输入源前后围绕当前值读取复核 UUID。按硬件量程报告误差。默认快照只读五项，亮度报告、能力声明、RGB 增益与黑电平按需查询。
InputPreset.swift: 以 UUID 隔离输入源存档。保留组内顺序，排除隐藏项。关闭自定后优先使用设备声明。保存和确认切换时复核旧配置，冲突时不写。
InputPresetEditor.swift: 区分手动编号、设备声明与自定列表。仅编辑本屏草稿，保存不切换设备。切换前显示名称、编号及断开画面的提示。
HardwarePanel.swift: 背光快捷键触发刷新。按设备能力展示自动亮度、环境光和尼特读数。亮度、音量和对比度可分组同步。读到当前输入源后才挂载列表与编辑器。

[自定输入源](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/ddc/)按编号命名并分为四组。隐藏和分组只影响列表。写入沿用标准控制码 0x60。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
