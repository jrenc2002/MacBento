# Streaming/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

- StreamingPanel.swift 展示采集设置与实时滤镜。用户点击读取后才请求屏幕录制权限。
- StreamSession.swift 排除自身进程，向唯一播放窗口传递 ScreenCaptureKit 视频帧。退出窗口或断开屏幕时停止采集。
- StreamWindow.swift 在浮窗或目标屏幕使用 Metal 绘制最新帧。窗口不保存录像。
- StreamImage.swift 校验 .cube 三维色表，用 Core Image 旋转、镜像、缩放和调色。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
