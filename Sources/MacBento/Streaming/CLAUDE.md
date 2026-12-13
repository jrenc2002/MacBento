# Streaming/
> L2 | 父级: [MacBento](../CLAUDE.md)

- StreamingPanel.swift 展示同屏窗口多选、逐路裁剪与滤镜。StreamOutputRow 逐路暂停、继续、显示或停止。只对已打开的输出显示画面预设。离页时取消读取、释放裁剪预览和候选清单。
- StreamPreset.swift 用独立字段保存裁剪、几何和视频滤镜。UserDefaults 最多保存 32 条，每个名称最多 40 字。版本未知、数据损坏或参数越界时保留原始偏好。
- StreamPresetControls.swift 按用户输入的名称保存与套用画面。替换和删除需要确认，写入时复核原记录。切换输出时丢弃未确认操作。
- StreamFilterControls.swift 将调节项分组绑定到所选窗口。关闭视频滤镜会保留参数，单独重置不改动色表或裁剪。
- StreamVideoFilters.swift 统一数值范围、默认值和预设校验。每个播放窗口保存自己的参数与开关，采集请求不含滤镜。
- StreamFilterPipeline.swift 按调色、细节、网纹、照片和混合的顺序构建 Core Image 操作。关闭时直接返回原图。
- StreamCropEditor.swift 从已有帧生成的缩略图上拖选区域，确认后只更新对应输出。
- StreamGeometry.swift 校验预设选区，统一左上角选区与左下角像素坐标，提供九点对齐。
- StreamRoutes.swift 把屏幕 UUID 与窗口所属进程绑定到采集请求。来源、帧率、尺寸上限与指针设置相同的播放窗口共用采集。暂停的输出不接收新帧。
- StreamSession.swift 按输出保留来源、浮窗状态与色表。最后一路暂停或停止即释放对应采集。继续前复核权限、设备与窗口身份。窗口组只采集原屏上全部勾选的外部窗口。离页使 SourceSnapshot 读取失效，保留穿透窗口的恢复命令。
- StreamWindow.swift 各输出独立控制透明度和鼠标穿透。浮窗可定位、锁定和隐藏标题栏。右键播放命令来自会话。暂停立即复制原图，释放共享帧。所有视图共享 Metal 队列和绘图上下文，最后一路关闭时释放绘图资源。
- StreamImage.swift 先裁剪原图，再旋转、镜像、缩放与应用 .cube 三维色表。逐窗口视频滤镜在补黑边之前执行。

[画中画暂停](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/picture-in-picture/)保留当前帧和窗口设置。继续时如设备、窗口或授权不符，维持暂停，等待用户重新选择来源。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
