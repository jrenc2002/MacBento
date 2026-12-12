# Streaming/
> L2 | 父级: [MacBento](../CLAUDE.md)

- StreamingPanel.swift 展示同屏窗口多选、输出列表、逐路裁剪与滤镜。点击读取才请求录屏权限。离页时取消读取、释放裁剪预览和候选清单。
- StreamFilterControls.swift 将调节项分组绑定到所选窗口。关闭视频滤镜会保留参数，单独重置不改动色表或裁剪。
- StreamVideoFilters.swift 统一数值范围和默认值。每个播放窗口保存自己的参数与开关，采集请求不含滤镜。
- StreamFilterPipeline.swift 按调色、细节、网纹、照片和混合的顺序构建 Core Image 操作。关闭时直接返回原图。
- StreamCropEditor.swift 从已有帧生成的缩略图上拖选区域，确认后只更新对应输出。
- StreamGeometry.swift 统一左上角选区与左下角像素坐标，提供九点对齐。
- StreamRoutes.swift 区分来源和播放窗口。相同来源、窗口集合、帧率、尺寸上限与指针设置共享一次采集。
- StreamSession.swift 用 SourceSnapshot 封装系统来源与候选名称。离页使读取失效，旧结果不能覆盖重新打开的页面。播放只保留所选路由和标题。窗口组排除自身并仅采集勾选窗口。控制页关闭后，窗口菜单仍能恢复穿透窗口。最后一路停止时移除命令并释放采集。
- StreamWindow.swift 各输出独立控制透明度和鼠标穿透。浮窗可定位、锁定和隐藏标题栏。所有视图共享 Metal 队列与绘图上下文，最后一路释放绘图资源。
- StreamImage.swift 先裁剪原图，再旋转、镜像、缩放与应用 .cube 三维色表。逐窗口视频滤镜在补黑边之前执行。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
