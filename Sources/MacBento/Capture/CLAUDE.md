# Capture/
> L2 | 父级: [MacBento](../CLAUDE.md)

- CapturePlan.swift 固化目的地、延时与截录屏选项。扩展名和文件格式共用标识。仅主屏截屏可带指针，仅窗口截屏可去阴影。录屏时限独立于倒计时。
- RecordingSelection.swift 用透明窗口在单块屏幕框选。只交付左上角为原点的矩形。退出前关闭全部选框。
- CaptureController.swift 面板与快捷键共用应用偏好和任务。倒计时结束后按需暂时隐藏调光遮罩。录屏由系统工具限时，也可提前停止。工具退出后恢复窗口并核验文件。
- CapturePanel.swift 保存到图片时可选 PNG、JPEG 或 TIFF。直接截屏可暂时隐藏遮罩。无声录屏默认手动停止。系统工具栏独立运行。

本机 `man screencapture` 定义截屏、矩形和视频参数。系统工具禁止把 `-i` 和 `-v` 合用。
[系统截屏工具栏](https://support.apple.com/en-us/102618) 自行决定保存和声音选项。
[截屏时隐藏调光遮罩](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/image-adjustments/)只用于 MacBento 直接发起的截图。应用不监听系统截屏。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
