# Power/
> L2 | 父级: [MacBento](../CLAUDE.md)

- BatterySnapshot.swift 按同一电源的最大容量换算剩余电量。按供电与充电标志选取估时。菜单和快捷指令只读取此快照。
- BatteryDetail.swift 兼容驱动顶层与 BatteryData 容量字段。保留循环次数和适配器标称功率。电流与供电状态一致才估算电池功率。
- BatteryPanel.swift 随页面接入和释放电源事件源。分开展示系统状态和带读取时间的容量与功率。打开页面或点击“刷新”时读取驱动详情。

[IOKit 电源描述](https://developer.apple.com/documentation/iokit/1523867-iopsgetpowersourcedescription)允许字段缺失。不得用最大容量字段推算健康度。
[电源通知](https://developer.apple.com/documentation/iokit/1523868-iopsnotificationcreaterunloopsou)触发快照更新。[ProcessInfo](https://developer.apple.com/documentation/foundation/processinfo)单独报告低电量模式和热状态。
[驱动字段](https://github.com/apple-oss-distributions/xnu/blob/main/iokit/IOKit/pwr_mgt/IOPMPowerSource.h)按毫伏和毫安换算电池端功率。[适配器功率](https://developer.apple.com/documentation/iokit/1523866-iopscopyexternalpoweradapterdeta)单独以瓦显示。
[容量字段随系统版本变化](https://tendmac.app/guides/macos-27-battery-data-ioreg)。满充与设计容量之比只描述驱动读数。系统健康状况沿用系统报告。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
