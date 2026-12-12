# Layout/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

成员清单

- LayoutDraft.swift 按设备 UUID 精确匹配布局。比较镜像副屏时忽略系统决定的位置。
- LayoutSession.swift 合并一秒内的变更。手动与自动试用共用 CoreGraphics 事务。确认后保留到注销，超时还原。
- LayoutProtection.swift 监听屏幕和唤醒通知。在独立窗口确认后台试用。按住 ⌥ 启动可停用保护。
- LayoutPanel.swift 展示拖动预览、主屏和镜像选项。用户可选一份已存布局作为保护目标，默认关闭。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
