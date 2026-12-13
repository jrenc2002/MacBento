# Capture/
> L2 | 父级: [MacBento](../CLAUDE.md)

- CaptureDisplay.swift 复用 DisplayCatalog 的桌面和 UUID。只列出唤醒的独立屏和镜像源。拒绝重复身份、重叠边界和过期快照。菜单与快捷键锁定点击时的主屏。
- CapturePlan.swift 固化整屏目标、目的地、文件格式和时限。仅面板能传入两个独立的音源选择。请求系统声音时不生成命令行参数。
- RecordingMicrophone.swift 用户选择麦克风并发起录制后检查用途说明、权限和默认输入。框选或倒计时后复核输入。独立核验影片音轨，按音源提示缺轨。
- ScreenRegion.swift 在采集前限定单屏选区、显示器身份和输出尺寸。识别和系统声音录屏共用过滤器入口。识别只取一帧，不保存或复制。
- SystemRecordingPlan.swift 点击录制时核对授权。倒计时前锁定目标。由已有像素预算生成偶数画布。状态机分开确认流停止和影片封装。
- SystemRecording.swift 在 macOS 15 及以上按需创建流和 MOV 输出。只在勾选时启用麦克风。收到开始事件再计时。启动和封装分别限时 15 秒，异常时释放输出。
- RecordingSelection.swift 录屏和识别共用透明窗口，在单块屏幕框选。只交付左上角为原点的矩形。退出前关闭全部选框。
- CaptureController.swift 识别、截屏和录屏共用主窗口隐藏及恢复逻辑。活动任务独占采集。整屏或系统声音选区目标失效即中断。退出时等待本进程的录制封装。音轨异常保留文件。
- CapturePanel.swift CaptureDisplayPicker 共选整屏目标，失效后等待用户重选。点击才置顶图片。RecordingAudioOptions 默认无声，启动任务或离页后清空两个音源选择。
- PinnedImage.swift 登记截图身份。置顶、图片取色和批量导出共用本地文件身份与大小核验。PinDecoder 串行按方向解码首帧。浮窗只保留最多两百万像素的预览。复制时从预览生成 PNG。
- PinnedCaptures.swift 成功保存的截图替换最近记录，文件失效时不退回旧图。面板与菜单共用三张浮窗限额。每张可独立缩放和调整透明度。关闭即释放视图，全部关闭还会取消在途请求。

[屏幕识别](https://developer.apple.com/documentation/screencapturekit/scscreenshotmanager)仅在用户点击时请求屏幕录制权限。选区使用[显示器局部点坐标](https://developer.apple.com/documentation/screencapturekit/scstreamconfiguration/sourcerect)。交付前复核桌面。

本机 `man screencapture` 定义截屏、矩形和视频参数。系统工具禁止把 `-i` 和 `-v` 合用。
[麦克风授权](https://developer.apple.com/documentation/avfoundation/requesting-authorization-to-capture-and-save-media)与系统音效权限分开。音轨存在只代表影片含音频轨道。
[录制到文件](https://developer.apple.com/videos/play/wwdc2024/10088/?time=521)由 SCRecordingOutput 同步封装画面与音频。选区只限制画面。录入系统声音仍包含其他应用的声音。流停止后需要等待文件回调。
[系统截屏工具栏](https://support.apple.com/en-us/102618) 自行决定保存和声音选项。
[截屏时隐藏调光遮罩](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/image-adjustments/)只用于 MacBento 直接发起的截图。应用不监听系统截屏。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
