# Advanced/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

- AdvancedDisplayAPI.swift 复用 DisplayCatalog 身份。运行时核验 MonitorPanel 方法。读取屏幕能力，按当前设备执行方向、HDR、参考模式和连接请求。
- DisplayTrial.swift 持有独立的预览周期。核实系统读数，计时恢复，保留本次运行断开的显示器。
- AdvancedPanel.swift 用原生表单呈现能力和错误。独立确认窗在显示器从侧栏消失后仍可操作。

断开前再次检查实体屏。仅在应用生命周期内提交断开操作。
[基础款 M3 的内建屏](https://github.com/waydabber/BetterDisplay/issues/4723) 保持连接，防止无法重新点亮。
切换输出后，以系统读回值为准。不得把提交成功等同于生效。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
