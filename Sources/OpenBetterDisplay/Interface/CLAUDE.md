# Interface/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

- Workspace.swift 启动布局保护，合并屏幕变更事件。按显示器身份保存收藏和显示器组。
- ControlWindow.swift 用系统侧栏组织设备与工具，在切屏时重建详情。
- StatusMenu.swift 区分左右键，弹窗关闭时释放托管视图。
- QuickMenu.swift 按需装载单个屏幕的菜单栏控制。
- ScaleControls.swift 复用缩放滑块、精确模式、试用确认和软件亮度滑块。
- HardwareBrightness.swift 首次渲染先挂载读取状态，异步显示硬件当前值，结束拖动时才发送设置。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
