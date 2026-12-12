# Diagnostics/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

EDIDRecord.swift: 校验显示器识别数据的长度和校验和，解析基本块与 CTA 扩展。原始字节用于无损导出。
DisplayOverride.swift: 将用户选择的识别数据和逻辑尺寸编码为覆盖文件。仅接受与当前显示器同型号的有效数据。
DiagnosticsPanel.swift: 从 Hardware 读取当前屏幕，隔离导入文件和设备读数。导出由用户选定路径，不改系统配置。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
