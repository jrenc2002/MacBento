# Interface/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

- Workspace.swift 分发桌面变化，区分活动和缺席的内建屏。按设备身份收藏当前或指定模式，保存显示器组。快捷键复用硬件亮度、模式试用和显示器睡眠。
- LidModeSection.swift 显示角度和电源标志差异。开关由 LidModeController 持久保存。
- BuiltInPanel.swift 承载模拟合盖设置，引导用户开盖、取消镜像或重连。待系统确认后切回内建屏概览。
- ControlWindow.swift 用系统侧栏组织设备与工具，在切屏时重建详情。
- StatusMenu.swift 区分左右键，按 UUID 记住本次选屏。拓扑变化时关闭弹窗。
- QuickMenu.swift 显示屏盖角度。使用 AppKit 控制单个屏幕与声音。写入前核对在线设备身份。
- MenuControls.swift 构建原生菜单行。统一显示百分数和读数缺失提示。
- ScaleControls.swift 复用缩放滑块、精确模式、试用确认和软件亮度滑块。提供模式浏览入口。
- ModeBrowser.swift 按桌面或渲染尺寸搜索。密度、宽高比、刷新率和收藏取交集。仅显式试用时请求 ModeTrial。
- HardwareBrightness.swift 概览页先展示读取状态，响应背光变化通知，异步重读当前值，结束拖动时才发送设置。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
