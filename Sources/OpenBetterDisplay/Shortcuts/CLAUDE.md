# Shortcuts/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

- BacklightKeys.swift 固定内建屏或跟随指针选屏。按 UUID 合并读写期间的连续按键。
- ScreenShortcut.swift 在指针屏的可用模式间循环收藏。切换 HiDPI 保持桌面尺寸，调刷新率保持渲染尺寸。睡眠针对所有显示器。
- ShortcutKey.swift 将物理按键和修饰键转换为 Carbon 热键。用键码判重，按键名仅供显示。
- ShortcutController.swift 在主线程注册全局快捷键。应用启动时通过 start(perform:) 注入动作。只在录入期间监听本地按键。
- ShortcutFeedback.swift 在指针所在屏幕复用一个无焦点浮窗。连续操作会延长提示时间。
- ShortcutsPanel.swift 说明指针屏试用和全屏睡眠。显示快捷键、冲突与菜单栏启动选项。通过 SMAppService 读取和更改主应用的登录启动状态。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
