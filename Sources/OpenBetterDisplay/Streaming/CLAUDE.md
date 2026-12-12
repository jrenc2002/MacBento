# Streaming/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

- StreamingPanel.swift 展示同屏窗口多选、输出列表、逐路裁剪与滤镜。点击读取才请求录屏权限。
- StreamCropEditor.swift 从已有帧生成的缩略图上拖选区域，确认后只更新对应输出。
- StreamGeometry.swift 统一左上角选区与左下角像素坐标，提供九点对齐。
- StreamRoutes.swift 区分来源和播放窗口。相同来源、窗口集合、帧率、尺寸上限与指针设置共享一次采集。
- StreamSession.swift 排除自身进程。窗口组仅采集勾选的窗口。关闭或断屏时移除对应输出，最后一路释放 ScreenCaptureKit 采集。
- StreamWindow.swift 让多个浮窗和全屏输出共享 Metal 队列与绘图上下文。视图只保留最新帧，最后一个视图释放后归还绘图资源。
- StreamImage.swift 先裁剪原图，再旋转、镜像、缩放与应用 .cube 三维色表。像素直映和整数缩放按像素边界对齐。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
