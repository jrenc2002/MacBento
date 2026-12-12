# Layout/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

成员清单

- LayoutDraft.swift 以主屏左上角为原点。计算边缘吸附、镜像关系和按设备 UUID 恢复的布局。
- LayoutSession.swift 从 CoreGraphics 读取在线屏。事务试用布局，确认后保留到注销，超时还原。
- LayoutPanel.swift 展示拖动预览、主屏和镜像选项。草稿经用户确认才交给 LayoutSession。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
