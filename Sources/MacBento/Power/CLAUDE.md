# Power/
> L2 | 父级: [MacBento](../CLAUDE.md)

- BatterySnapshot.swift 只读内建电池。容量按同一电源的最大容量换算。根据供电与充电标志选取估时。只在详情页查询循环次数。
- BatteryPanel.swift 以实际百分数绘制电量。显示健康状况、低电量模式和整机热状态。随页面接入和释放电源事件源。

[IOKit 电源描述](https://developer.apple.com/documentation/iokit/1523867-iopsgetpowersourcedescription)允许字段缺失。不得用最大容量字段推算健康度。
[电源通知](https://developer.apple.com/documentation/iokit/1523868-iopsnotificationcreaterunloopsou)触发快照更新。[ProcessInfo](https://developer.apple.com/documentation/foundation/processinfo)单独报告低电量模式和热状态。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
