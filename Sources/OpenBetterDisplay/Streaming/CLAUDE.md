# Streaming/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

- StreamingPanel.swift 展示同屏窗口多选、输出列表、逐路裁剪与滤镜。点击读取才请求录屏权限。每路输出单独提供恢复窗口按钮。
- StreamCropEditor.swift 从已有帧生成的缩略图上拖选区域，确认后只更新对应输出。
- StreamGeometry.swift 统一左上角选区与左下角像素坐标，提供九点对齐。
- StreamRoutes.swift 区分来源和播放窗口。相同来源、窗口集合、帧率、尺寸上限与指针设置共享一次采集。
- StreamSession.swift 排除自身进程。窗口组仅采集勾选的窗口。控制页关闭后，应用的窗口菜单仍可恢复穿透窗口。最后一路停止时移除菜单命令并释放采集。
- StreamWindow.swift 各输出独立控制透明度和鼠标穿透。浮窗可定位、锁定和隐藏标题栏。所有视图共享 Metal 队列与绘图上下文，最后一路释放绘图资源。
- StreamImage.swift 先裁剪原图，再旋转、镜像、缩放与应用 .cube 三维色表。像素直映和整数缩放按像素边界对齐。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
