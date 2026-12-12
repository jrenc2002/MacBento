# Advanced/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

- AdvancedDisplayAPI.swift 复用 DisplayCatalog 在线状态与身份。为命令和快捷键区分实体、虚拟与未知设备。从 CoreDisplay 或唯一匹配的端口读取系统 EDID。核验 MonitorPanel 方法后执行方向、HDR、参考模式和连接请求。
- BuiltInRecovery.swift 从系统清单和电源服务区分断开、合盖和镜像。重连前再次核对设备身份。
- DisplayTrial.swift 核实手动重连和试用结果。仅自动恢复本次运行断开的显示器。
- AdvancedPanel.swift 用原生表单呈现能力和错误。后台读取时序表。独立确认窗在显示器从侧栏消失后仍可操作。
- DisplaySignal.swift 从系统指定的 IOKit 路径读取当前时序。过滤虚拟与不安全的颜色组合，仅列出候选格式。

断开前再次检查实体屏。仅在应用生命周期内提交断开操作。
[基础款 M3 的内建屏](https://github.com/waydabber/BetterDisplay/issues/4723) 保持连接，防止无法重新点亮。
切换输出后，以系统读回值为准。不得把提交成功等同于生效。

[连接格式](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/color-mode/) 与渲染位深分开。仅将 DPTimingModeId 用作时序编号。
[IOAV 编码](https://forums.macrumors.com/threads/diy-5k-monitor-success.2253100/page-21?post=32158478) 中，DynamicRange 表示电平范围，EOTF 表示传递曲线。候选评分不证明当前选中状态。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
