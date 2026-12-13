# Power/
> L2 | 父级: [MacBento](../CLAUDE.md)

- BatterySnapshot.swift 按同一电源的最大容量换算剩余电量。按供电与充电标志选取估时。菜单和快捷指令只读取此快照。
- BatteryDetail.swift 兼容驱动顶层与 BatteryData 容量字段。保留循环次数和适配器标称功率。电流与供电状态一致才估算电池功率。
- BatteryTrend.swift 仅在展开时读首帧并每十秒取样。用连续时钟保留最近十分钟，最多 61 点。功率充正放负。按字段在缺测和时间缺口处断线，停止后释放任务与历史。
- BatteryTrendControls.swift 按实际间隔绘制电量和有方向的功率曲线。显示当前值和采样时长。向辅助功能提供各曲线的读数范围。
- AwakeSession.swift 按用户选择合并全局、按屏和临时请求。按屏规则只接受唯一的在线 UUID。限时请求共用一个连续时钟截止点。没有请求时释放电源句柄。
- AwakeControls.swift 电池页可结束本次或清除全部偏好。显示器高级页只改该屏规则。右键临时请求不更改偏好。
- SleepAssertions.swift 只读 IOKit 请求快照。按进程汇总保持亮屏、阻止空闲休眠、阻止系统睡眠和网络请求。只保留进程编号、短名称、分类计数与时间。
- SleepAssertionControls.swift 查看或手动刷新时读取一次。分开显示空列表与读取失败。收起或离页时取消读取并释放快照。
- BatteryAlertIO.swift 用 IOPS 提供可取消的电源事件。分开通知授权和投递。仅单独开启提醒时申请权限，前台允许系统横幅。
- BatteryAlerts.swift 页面和已开启的提醒共用事件源与快照。分开判断电池供电降至低点、接通电源充到目标。首次有效读数和改值只取基线。退出不改偏好。
- BatteryPanel.swift 分列电量提醒的标题、阈值与步进按钮。防休眠设置下嵌入独立的请求列表。仅已有电视会话时挂载联动取消入口。按 WindowVisibility 在可见时加载驱动详情。展开趋势后每帧同步更新详情。隐藏或离页时停止采样并清空趋势、详情与请求列表。未开提醒时释放电源事件源。

[IOKit 电源请求](https://developer.apple.com/documentation/iokit/iopmlib_h/iopmassertiontypes)只限制空闲休眠。分别请求仅保持系统运行或同时保持屏幕唤醒。模拟合盖不读取这些规则。
[进程请求列表](https://github.com/apple-oss-distributions/PowerManagement/blob/main/pmset/pmset.m)沿用系统工具的开启级别和类型优先级。请求保持亮屏时，Mac 也不会因空闲而休眠。系统根据供电、网络和温度决定是否采纳请求。列表不读取请求标题或原因。

[IOKit 电源描述](https://developer.apple.com/documentation/iokit/1523867-iopsgetpowersourcedescription)允许字段缺失。不得用最大容量字段推算健康度。
[电源通知](https://developer.apple.com/documentation/iokit/1523868-iopsnotificationcreaterunloopsou)触发快照更新。[ProcessInfo](https://developer.apple.com/documentation/foundation/processinfo)单独报告低电量模式和热状态。
[本地通知授权](https://developer.apple.com/documentation/usernotifications/asking-permission-to-use-notifications)仅在用户操作时发起。每次越线投递前复核。提醒不控制充电。
[驱动字段](https://github.com/apple-oss-distributions/xnu/blob/main/iokit/IOKit/pwr_mgt/IOPMPowerSource.h)按毫伏和毫安换算电池端功率。[适配器功率](https://developer.apple.com/documentation/iokit/1523866-iopscopyexternalpoweradapterdeta)单独以瓦显示。
[容量字段随系统版本变化](https://tendmac.app/guides/macos-27-battery-data-ioreg)。满充与设计容量之比只描述驱动读数。系统健康状况沿用系统报告。
[电量与功率趋势](https://turhe123.github.io/charge-curve-trace/)采用独立纵轴。MacBento 只在本次展开期间保留数值，使用 [Canvas](https://developer.apple.com/documentation/swiftui/canvas) 绘制。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
