# Capture/
> L2 | 父级: [MacBento](../CLAUDE.md)

- CapturePlan.swift 固化一次请求的目标和延时。生成系统工具参数，区分文件、剪贴板和系统工具栏。
- RecordingSelection.swift 用透明窗口在单块屏幕框选。只交付左上角为原点的矩形。退出前关闭全部选框。
- CaptureController.swift 面板与快捷键共用一次任务。暂时隐藏主窗口，管理倒计时、菜单栏停止按钮与系统子进程。完成后核验文件。
- CapturePanel.swift 用共用玻璃背景区分截屏和无声录屏，单独提供系统工具栏。用户发起操作前不读取屏幕。

本机 `man screencapture` 定义截屏、矩形和视频参数。系统工具禁止把 `-i` 和 `-v` 合用。
[系统截屏工具栏](https://support.apple.com/en-us/102618) 自行决定保存和声音选项。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
