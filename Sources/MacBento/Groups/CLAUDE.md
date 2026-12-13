# Groups/
> L2 | 父级: [MacBento](../CLAUDE.md)

- DisplayGroup.swift 逐项计算来源和接收成员。未自定时沿用组来源和全体成员。自定名单与主屏条件取交集，空名单不触发同步。软件亮度、硬件亮度、硬件对比度和显示器音量可逐项选择同步变化量。旧组保留同值同步。重叠组只合并直接目标，同值优先。ScaleMatch 按物理宽度匹配逻辑尺寸。
- GroupControls.swift 从当前快照提取唯一在线 UUID 和主屏。同步跳过身份冲突的成员。单屏操作先写来源，再按屏幕顺序分发。GroupLevelPlan 按接收屏分发同值或实测变化量。软件亮度只读本屏会话。硬件队列核对 UUID、原始量程和读回，跳过无变化的相对调节。全屏快捷键跳过二次分发。隔离单屏错误和正在试用的色彩配置。
- GroupsPanel.swift 在本地草稿中编辑成员、默认来源和全员在线条件。GroupRouteEditor 为每个项目单独选择来源、接收屏幕与主屏限制。同步变化量独立于自定名单。保存后才更新组。界面尺寸按需单屏试用。

[同步变化量](https://betterdisplay.pro/guide/interface-reference/settings/groups/group/synchronization/)按本次调节前后的百分比差计算。各接收屏单独限幅，达到边界后不再保留原差值。仅在手动调节时计算，不监听外部变化。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
