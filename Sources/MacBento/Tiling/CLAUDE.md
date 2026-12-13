# Tiling/
> L2 | 父级: [MacBento](../CLAUDE.md)

- WindowTile.swift 按窗口交叠面积选屏并换算跨屏位置。预设和自选网格共用分割线、间距和余数分配。
- WindowStep.swift 按 8、32 或 64 点微移或缩放。贴边与微移只改变位置。缩放时单边固定，两边都贴住或都悬空时保持中心。
- WindowGrid.swift 将相对行列转换为选区，限 2 至 12 行和列。普通分屏按窗口选屏，边角拖动按指针选屏。两者共用间距和取整。
- WindowPreset.swift 最多保存 32 条命名网格。同一存档按需保存八个区域引用，省略项沿用默认。替换前核对旧记录，删除时关闭引用区域。未知版本、错配引用或越界数据保留原样。
- WindowAccess.swift 只读选屏接受全屏窗口。手动分屏允许回退同一应用主窗口。拖动分屏只用短超时查询前台焦点。预检时核对写权限，提交前比对原位，跨屏补写并在失败时尝试还原。
- WindowPair.swift 用单窗分割线排列两个窗口。交换位置与成对还原使用实际尺寸。先预检两窗，再逐窗复核身份与位置。第二窗失败时撤回第一窗。
- WindowSnap.swift 先定位指针所在屏的四边或四角，再选择默认布局、命名网格或关闭。窗口必须跟随指针平移。松手时复核候选框、间距、绑定和桌面。
- WindowSnapSession.swift 开启后只旁听外部左键按下。按住 ⇧ 才读取焦点和区域绑定。松手和延迟写入前重查绑定与窗口，避免覆盖其他平铺操作。
- WindowTiler.swift 单窗微调与分屏都在写入前复核原位。按最近应用顺序核对两窗。拖动成功后反馈布局名并记住按下前的位置。按窗口保存最多 20 个起点，按同次写入的编号匹配双窗还原。
- TilingPanel.swift “窗口微调”只在面板保留步长。“自定边角区域”展开时读取绑定，复用网格预设清单。保存配置不申请权限或开启拖动监听。替换和删除需确认。双窗按最近应用顺序预览。

[Rectangle 边角区域](https://rectangleapp.com/pro/docs/snap-areas/)分别配置四边和四角。[苹果平铺](https://support.apple.com/guide/mac-help/tile-app-windows-mchlef287e5d/mac)已使用 ⌥。这里要求 ⇧，沿用[只读全局监听](https://developer.apple.com/documentation/appkit/nsevent/addglobalmonitorforevents%28matching%3Ahandler%3A%29)，不更改系统设置。

[Rectangle 的移动与缩放规则](https://rectangleapp.com/pro/docs/terminal-commands/)区分贴边和调整尺寸。MacBento 使用辅助功能的逻辑点，复用单窗分屏的间距与还原记录。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
