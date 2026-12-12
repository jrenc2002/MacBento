# Interface/
> L2 | 父级: [MacBento](../CLAUDE.md)

- Workspace.swift 按模拟合盖、布局保护、自动连接虚拟屏和非空快捷键判断是否立即启动。分发桌面变化与工具动作。亮度键按需查询焦点，模式键跟随指针。
- LidModeSection.swift 显示角度和电源标志差异。开关由 LidModeController 持久保存。
- BuiltInPanel.swift 承载模拟合盖设置，引导用户开盖、取消镜像或重连。待系统确认后切回内建屏概览。
- ControlWindow.swift 用 ToolGroup 生成侧栏。按选择挂载详情。活动监控的采样会话归该页所有。切换屏幕时重建详情。
- ToolsPanel.swift 组合常用入口、设备和固定工具。按名称或功能筛选。只给控件背景分组渲染液态玻璃，深色文字沿用系统配色。
- StatusMenu.swift 按需获取工作区。右键可分屏、截屏、录屏和查看电量。左键按 UUID 记住本次选屏。拓扑变化时关闭弹窗。
- QuickMenu.swift 打开时读取电量，直接进入常用工具。显示屏盖角度，控制屏幕与声音，标出主音量来源和会话故障。
- MenuControls.swift 构建原生菜单行。区分实际百分数、手动组合与缺失读数。
- ScaleControls.swift 复用缩放滑块、精确模式、试用确认和软件亮度滑块。提供模式浏览入口。
- ModeBrowser.swift 按桌面或渲染尺寸搜索。密度、宽高比、刷新率和收藏取交集。仅显式试用时请求 ModeTrial。
- HardwareBrightness.swift 概览页先展示读取状态，响应背光变化通知，异步重读当前值，结束拖动时才发送设置。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
