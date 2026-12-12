# Interface/
> L2 | 父级: [MacBento](../CLAUDE.md)

- Workspace.swift 按需加载桌面与菜单。复用已启动的合盖控制器。向它提供试用状态，分发桌面变化与工具动作。亮度键按需查询焦点，模式键跟随指针。单屏动作回传受调节屏幕。亮度与音量共用按键步长。组合亮度按屏核实身份和启用状态。
- LidModeSection.swift 展示铰链角度与电源标志差异。分列模拟合盖开关与无外屏睡眠复选框。把窗口可见性和偏好交给 LidModeController。
- BuiltInPanel.swift 承载模拟合盖设置，引导用户开盖、取消镜像或重连。待系统确认后切回内建屏概览。
- ControlWindow.swift 用 ToolGroup 生成侧栏。按选择挂载详情。图片转文字和二维码共用选图入口。活动监控的采样会话归该页所有。切换屏幕时重建详情。
- ToolsPanel.swift 组合常用入口、设备和固定工具。按名称或功能筛选。二维码归入常用工具，电池与活动监控归入控制。只给控件背景分组渲染液态玻璃，深色文字沿用系统配色。
- StatusMenu.swift 按需获取工作区。右键可分屏、截录屏、打开二维码和查看电量。左键按 UUID 记住本次选屏。拓扑变化时关闭弹窗。
- QuickMenu.swift 打开时读取电量并复用音频设备清单。显示屏盖角度和主音量来源。选屏时加载该屏的组合亮度选项。
- MenuControls.swift 构建原生菜单行。区分实际百分数、手动组合与缺失读数。亮度手动状态以切换点为滑块起点。
- ScaleControls.swift 复用缩放滑块、精确模式、试用确认和软件亮度滑块。提供模式浏览入口。
- ModeBrowser.swift 按桌面或渲染尺寸搜索。密度、宽高比、刷新率和收藏取交集。仅显式试用时请求 ModeTrial。
- HardwareBrightness.swift 概览按设备记住组合开关、切换点与硬件下限。拖动时预览两路数值，松开后提交。收到通知后重读实际背光。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
