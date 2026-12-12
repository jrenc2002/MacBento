# Interface/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

- Workspace.swift 合并通知后更新虚拟屏连接条件，分开保存活动桌面与缺席的内建屏。按设备身份保存收藏和显示器组，分派硬件亮度快捷键。
- BuiltInPanel.swift 引导用户开盖、取消镜像或重连。待系统确认后切回内建屏概览。
- ControlWindow.swift 用系统侧栏组织设备与工具，在切屏时重建详情。
- StatusMenu.swift 区分左右键，弹窗关闭时释放托管视图。
- QuickMenu.swift 按需装载单个屏幕的控制。内建屏缺席时提供恢复页入口。
- ScaleControls.swift 复用缩放滑块、精确模式、试用确认和软件亮度滑块。
- HardwareBrightness.swift 首次渲染先挂载读取状态，响应背光变化通知，异步重读当前值，结束拖动时才发送设置。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
