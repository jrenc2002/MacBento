# Layout/
> L2 | 父级: [MacBento](../CLAUDE.md)

成员清单

- LayoutDraft.swift 从在线列表分配编号。应用落点后重设主屏原点。存档只匹配非空唯一 UUID。镜像副屏只恢复来源。重命名保留布局身份，删除和改名前核对完整旧记录。
- LayoutAlignment.swift 组合方向与锚点，按参照屏计算十二个贴边位置。与拖动共用落点算法，拒绝与其他桌面重叠。LayoutPreview 按当前桌面尺寸展示对齐和存档缩略图。
- LayoutGuide.swift 按拖动前比例换算桌面坐标。参考线与落点取自同一次选位。优先贴边并对齐中心或边缘，剩余偏移可按网格取整。
- LayoutIdentification.swift 点击后核对当前桌面与设备身份。镜像副屏和来源共用编号提示。浮窗忽略鼠标，三秒后或离页时销毁。
- LayoutSession.swift 合并一秒内的变更。载入只更新草稿，改名不触发重新保护。手动与自动试用共用 CoreGraphics 事务。确认后保留到注销，超时还原。
- LayoutProtection.swift 监听屏幕和唤醒通知。在独立窗口确认后台试用。按住 ⌥ 启动可停用保护。
- LayoutPanel.swift 显示拖动预览和参考线。可按住 ⇧ 暂停吸附，或按住 ⌥ 点按识别单屏。已存布局按编号列出主屏与镜像来源，允许预览、重命名和确认删除。无法读取时保留原存档。

[排列画布](https://betterdisplay.pro/guide/interface-reference/app-menu/tools/move-displays/)提供拖动参考。[参照屏对齐](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/move-display/)仅允许两屏共用一段边。网格只作用于拖动。两种操作只改草稿。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
