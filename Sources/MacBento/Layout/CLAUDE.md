# Layout/
> L2 | 父级: [MacBento](../CLAUDE.md)

成员清单

- LayoutDraft.swift 从在线列表分配编号。应用落点后重设主屏原点。按 UUID 匹配布局时忽略镜像副屏的位置。
- LayoutGuide.swift 按拖动前比例换算桌面坐标。参考线与落点取自同一次选位。优先贴边并对齐中心或边缘，剩余偏移可按网格取整。
- LayoutIdentification.swift 点击后核对当前桌面与设备身份。镜像副屏和来源共用编号提示。浮窗忽略鼠标，三秒后或离页时销毁。
- LayoutSession.swift 合并一秒内的变更。手动与自动试用共用 CoreGraphics 事务。确认后保留到注销，超时还原。
- LayoutProtection.swift 监听屏幕和唤醒通知。在独立窗口确认后台试用。按住 ⌥ 启动可停用保护。
- LayoutPanel.swift 显示拖动预览和参考线。可按住 ⇧ 暂停吸附，或按住 ⌥ 点按识别单屏。主屏、镜像与保护仍沿用试用流程。

[排列画布](https://betterdisplay.pro/guide/interface-reference/app-menu/tools/move-displays/)提供按键和对齐参考。网格仅在本页生效，拖动只改草稿。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
