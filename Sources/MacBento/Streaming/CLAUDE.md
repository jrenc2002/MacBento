# Streaming/
> L2 | 父级: [MacBento](../CLAUDE.md)

- StreamingPanel.swift 展示同屏窗口多选、逐路裁剪与滤镜。StreamOutputRow 逐路暂停、继续、显示或停止。可交互的整屏画中画显示定位提示。画面预设只用于已打开的输出。画中画方案可独立重开。离页时取消读取、释放裁剪预览和候选清单。
- StreamPreset.swift 用独立字段保存裁剪、几何和视频滤镜。StreamRecordStore 为画面预设和画中画方案分开存档。每类最多 32 条，名称最多 40 字。版本未知、数据损坏或参数越界时保留原始偏好。
- StreamRecordEditor.swift 两类存档共用确认、冲突提示和重读。页面挂载时才读取对应偏好。覆盖前复核输出编号，删除前复核原记录。
- StreamPresetControls.swift 按用户输入的名称保存与套用画面。替换和删除需要确认，写入时复核原记录。切换输出时丢弃未确认操作。
- StreamSetup.swift 在画面预设之外只记录整屏 UUID、帧率、长边上限和指针选择。复用面板档位校验。仅原屏能唯一匹配时才重建请求。
- StreamSetupControls.swift 为整屏浮窗提供命名保存。StreamSetupRow 显示采集选项并允许手动打开或删除。无活动输出时仍可使用已有方案。
- StreamFilterControls.swift 将调节项分组绑定到所选窗口。关闭视频滤镜会保留参数，单独重置不改动色表或裁剪。
- StreamVideoFilters.swift 统一数值范围、默认值和预设校验。每个播放窗口保存自己的参数与开关，采集请求不含滤镜。
- StreamFilterPipeline.swift 按调色、细节、网纹、照片和混合的顺序构建 Core Image 操作。关闭时直接返回原图。
- StreamCropEditor.swift 从已有帧生成的缩略图上拖选区域，确认后只更新对应输出。
- StreamGeometry.swift 校验预设选区，统一左上角选区与左下角像素坐标，提供九点对齐。
- StreamRoutes.swift 把屏幕 UUID 与窗口所属进程绑定到采集请求。向画中画方案提供只读 UUID。来源、帧率、尺寸上限与指针设置相同的播放窗口共用采集。暂停的输出不接收新帧。
- StreamPointer.swift 反算画布像素与原屏桌面坐标。只接受已绑定身份的独立整屏，拒绝黑边、窗口和窗口组。移动前复核显示编号、UUID、位置、尺寸与旋转。
- StreamSession.swift 同一采集共享原屏身份与位置。暂停或停止即撤销该路定位。最后一路暂停或停止即释放采集。继续前复核权限、设备与窗口身份。窗口组只采集原屏上全部勾选的外部窗口。重开方案在读取来源前后复核权限和独立屏身份。只创建浮窗，保留新建输出草稿。离页作废未完成的读取，保留穿透窗口的恢复命令。
- StreamWindow.swift 各输出独立控制透明度和鼠标穿透。浮窗可定位、锁定和隐藏标题栏。⌘ 点按或右键定位只移动指针，不发送点击。拖动或画面几何失效时放弃定位。右键播放命令来自会话。暂停立即复制原图，释放共享帧。所有视图共享 Metal 队列和绘图上下文，最后一路关闭时释放绘图资源。
- StreamImage.swift 绘制与指针共用选区、朝向和画面变换。先裁剪原图，再旋转、镜像、缩放与应用 .cube 三维色表。逐窗口视频滤镜在补黑边之前执行。

[画中画暂停](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/picture-in-picture/)保留当前帧和窗口设置。继续时如设备、窗口或授权不符，维持暂停，等待用户重新选择来源。

画中画方案只在点按时重开。新浮窗使用默认窗口选项和原色。方案不保存帧、窗口标题、文件路径或色表。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
