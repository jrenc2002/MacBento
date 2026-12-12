# Shortcuts/
> L2 | 父级: [MacBento](../CLAUDE.md)

- BacklightKeys.swift 固定内建屏或跟随指针选屏。按 UUID 合并读写期间的连续按键。
- ScreenShortcut.swift 在指针屏的可用模式间循环收藏。切换 HiDPI 保持桌面尺寸，调刷新率保持渲染尺寸。睡眠针对所有显示器。
- ShortcutKey.swift 将物理按键和修饰键转换为 Carbon 热键。以稳定动作名映射分屏、截屏与录屏，按键码判重。
- ShortcutController.swift 启动判断兼容旧版空集合。删除最后一项时清除绑定偏好。工作区启动时在主线程注册全局快捷键并注入动作。只在录入期间监听本地按键。
- ShortcutFeedback.swift 在指针所在屏幕复用一个无焦点浮窗。连续操作会延长提示时间。
- ShortcutsPanel.swift 按名称筛选快捷键，显示冲突与菜单栏启动选项。通过 SMAppService 读取和更改主应用的登录启动状态。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
