# Capture/
> L2 | 父级: [MacBento](../CLAUDE.md)

- CaptureDisplay.swift 复用 DisplayCatalog 的桌面和 UUID。只列出唤醒的独立屏和镜像源。拒绝重复身份、重叠边界和过期快照。菜单与快捷键锁定点击时的主屏。
- CapturePlan.swift 固化整屏目标、目的地、文件格式和时限。主屏使用系统主屏参数。副屏按完整桌面坐标采集。只有面板直接录屏能向系统请求默认输入。
- RecordingMicrophone.swift 用户点击录制后检查用途说明、权限和默认输入。框选或倒计时后复核输入。系统写完影片后独立核验音轨。
- ScreenRegion.swift 在采集前限定单屏选区、显示器身份和输出尺寸。通过 ScreenCaptureKit 只取一帧，不保存或复制。
- RecordingSelection.swift 录屏和识别共用透明窗口，在单块屏幕框选。只交付左上角为原点的矩形。退出前关闭全部选框。
- CaptureController.swift 识别与截录屏共用主窗口隐藏及恢复逻辑。选框至交付图像期间拒绝其他采集请求。等待倒计时与遮罩隐藏后复核整屏目标。仅任务期间监听目标变化，失效即中断。手动和定时停止共用核验流程。音轨异常保留文件。
- CapturePanel.swift CaptureDisplayPicker 为本页整屏截屏与录屏共选目标，不存入偏好。失效后等待用户重选。用户点击才置顶图片。录屏默认无声。麦克风选择发起任务或离页时清空。
- PinnedImage.swift 登记截图身份。置顶、图片取色和批量导出共用本地文件身份与大小核验。PinDecoder 串行按方向解码首帧。浮窗只保留最多两百万像素的预览。复制时从预览生成 PNG。
- PinnedCaptures.swift 成功保存的截图替换最近记录，文件失效时不退回旧图。面板与菜单共用三张浮窗限额。每张可独立缩放和调整透明度。关闭即释放视图，全部关闭还会取消在途请求。

[屏幕识别](https://developer.apple.com/documentation/screencapturekit/scscreenshotmanager)仅在用户点击时请求屏幕录制权限。选区使用[显示器局部点坐标](https://developer.apple.com/documentation/screencapturekit/scstreamconfiguration/sourcerect)。交付前复核桌面。

本机 `man screencapture` 定义截屏、矩形和视频参数。系统工具禁止把 `-i` 和 `-v` 合用。
[麦克风授权](https://developer.apple.com/documentation/avfoundation/requesting-authorization-to-capture-and-save-media)与系统音效权限分开。音轨存在只代表影片含音频轨道。
[系统截屏工具栏](https://support.apple.com/en-us/102618) 自行决定保存和声音选项。
[截屏时隐藏调光遮罩](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/image-adjustments/)只用于 MacBento 直接发起的截图。应用不监听系统截屏。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
