# Audio/
> L2 | 父级: [MacBento](../CLAUDE.md)

CoreAudioOutput.swift: 封装 Core Audio 属性地址与通知寿命。只读输出流，切换媒体默认设备，不改系统提示音。
AudioRouting.swift: 分开选择音量与静音来源。软件会话失败时保留选择，避免改写未选中的设备控制。
VolumeMapping.swift: 分段换算硬件和软件音量。重叠区以切换点为中心。硬件读数与软件位置不匹配时返回未知。
AudioController.swift: 菜单与详情页共用默认输出状态。按设备能力开放写入，切换输出时重建监听。
AudioPanel.swift: 原生声音面板与音量滑块。无法读取时显示原因，外接屏硬件控制留给 Hardware。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
