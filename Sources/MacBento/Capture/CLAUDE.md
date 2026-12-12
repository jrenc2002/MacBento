# Capture/
> L2 | 父级: [MacBento](../CLAUDE.md)

- CapturePlan.swift 固化目标和延时。只有主屏、选区和窗口的静态截屏可选剪贴板和隐藏调光遮罩。
- RecordingSelection.swift 用透明窗口在单块屏幕框选。只交付左上角为原点的矩形。退出前关闭全部选框。
- CaptureController.swift 面板与快捷键共用一次任务。暂时隐藏主窗口。倒计时结束后按需隐藏调光遮罩，系统工具退出时恢复。核验输出文件。
- CapturePanel.swift 区分直接截屏、无声录屏和系统工具栏。直接截屏的遮罩开关默认关闭。用户发起操作前不读取屏幕。

本机 `man screencapture` 定义截屏、矩形和视频参数。系统工具禁止把 `-i` 和 `-v` 合用。
[系统截屏工具栏](https://support.apple.com/en-us/102618) 自行决定保存和声音选项。
[截屏时隐藏调光遮罩](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/image-adjustments/)只用于 MacBento 直接发起的截图。应用不监听系统截屏。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
