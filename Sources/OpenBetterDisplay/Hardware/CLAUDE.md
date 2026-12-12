# Hardware/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

DDC.swift: 编解码显示器控制报文。校验目标、长度与校验和。拒绝无效读数。
MonitorConnection.swift: 将系统显示器与硬件标识唯一配对。封装 Apple 芯片与 Intel 的总线差异。
DisplayHardware.swift: 串行探测设备和写入设置。为界面与命令行提供归一化亮度和原始 EDID。
HardwarePanel.swift: 按实测能力展示控件。切换信号源前让用户确认，防止意外断画。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
