# Shortcuts/
> L2 | 父级: [MacBento](../CLAUDE.md)

- AdjustmentSteps.swift 按总格数换算标准与微调幅度。提供折叠编辑区，保留独立偏好和默认值。
- BacklightKeys.swift 对手动亮度键按指针、焦点、主屏或全部屏幕选屏。保留内建屏专用键。仅合并同屏、同量程的连续按键。组合亮度须先启用并核实当前位置。
- ScreenShortcut.swift 在指针屏的可用模式间循环收藏。切换 HiDPI 保持桌面尺寸，调刷新率保持渲染尺寸。睡眠针对所有显示器。
- ShortcutKey.swift 将物理按键和修饰键转换为 Carbon 热键。以稳定动作名区分内屏、通用亮度、分屏、二维码和截录屏，按键码判重。微调复用原动作的方向和目标。
- ShortcutController.swift 启动判断兼容旧版空集合。删除最后一项时清除绑定偏好。工作区启动时在主线程注册全局快捷键并注入动作。只在录入期间监听本地按键。
- FeedbackOptions.swift 独立选择提示屏幕、位置、进度条样式和百分比。受调节屏幕缺失时，退回指针屏。
- ShortcutFeedback.swift 在所选屏幕的可见区域显示玻璃浮窗。连按时复用，隐藏时释放视图与任务。
- ShortcutsPanel.swift 保存亮度键目标并挂载步长编辑区。焦点模式按需展示授权入口。筛选快捷键并显示冲突，通过 SMAppService 配置登录启动。

[亮度快捷键目标](https://betterdisplay.pro/guide/interface-reference/settings/keyboard/target-displays/)不影响显示模式键。默认沿用鼠标指针。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
