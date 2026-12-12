# Capture/
> L2 | 父级: [MacBento](../CLAUDE.md)

- CapturePlan.swift 固化目的地、文件格式和时限。区分主屏指针、窗口阴影和录屏点击标记。只有面板直接录屏能向系统请求默认输入。麦克风选择不进入偏好。
- RecordingMicrophone.swift 用户点击录制后检查用途说明、权限和默认输入。框选或倒计时后复核输入。系统写完影片后独立核验音轨。
- RecordingSelection.swift 用透明窗口在单块屏幕框选。只交付左上角为原点的矩形。退出前关闭全部选框。
- CaptureController.swift 面板与快捷键共用一次任务。倒计时后按需暂时隐藏遮罩。仅为已保存的截图登记文件身份。取消后忽略迟到的授权。手动和定时停止共用核验流程。音轨异常保留文件。
- CapturePanel.swift 截屏文件可选 PNG、JPEG 或 TIFF。用户点击才置顶图片。录屏默认无声。麦克风选择只在本页生效，发起任务或离页时清空。
- PinnedImage.swift 登记截图身份。置顶和批量导出共用本地文件身份与大小核验。PinDecoder 串行按方向解码首帧。浮窗只保留最多两百万像素的预览。复制时从预览生成 PNG。
- PinnedCaptures.swift 成功保存的截图替换最近记录，文件失效时不退回旧图。面板与菜单共用三张浮窗限额。每张可独立缩放和调整透明度。关闭即释放视图，全部关闭还会取消在途请求。

本机 `man screencapture` 定义截屏、矩形和视频参数。系统工具禁止把 `-i` 和 `-v` 合用。
[麦克风授权](https://developer.apple.com/documentation/avfoundation/requesting-authorization-to-capture-and-save-media)与系统音效权限分开。音轨存在只代表影片含音频轨道。
[系统截屏工具栏](https://support.apple.com/en-us/102618) 自行决定保存和声音选项。
[截屏时隐藏调光遮罩](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/image-adjustments/)只用于 MacBento 直接发起的截图。应用不监听系统截屏。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
