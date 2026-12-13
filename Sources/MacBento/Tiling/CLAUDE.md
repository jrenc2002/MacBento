# Tiling/
> L2 | 父级: [MacBento](../CLAUDE.md)

- WindowTile.swift 按窗口交叠面积选屏并换算跨屏位置。预设和自选网格共用分割线、间距和余数分配。
- WindowGrid.swift 将拖动或已校验的相对行列转换为选区。仅限 2 至 12 行和列。执行时按窗口所在屏幕换算尺寸。
- WindowPreset.swift 按需读取名称与网格，最多保存 32 条。替换和删除时复核旧记录。未知版本或越界数据保留原样。
- WindowAccess.swift 只读选屏接受全屏窗口。手动分屏允许回退同一应用主窗口。拖动分屏只用短超时查询前台焦点。预检时核对写权限，提交前比对原位，跨屏补写并在失败时尝试还原。
- WindowPair.swift 用单窗分割线排列两个窗口。交换位置与成对还原使用实际尺寸。先预检两窗，再逐窗复核身份与位置。第二窗失败时撤回第一窗。
- WindowSnap.swift 以指针所在屏的可用区域计算四边与四角。窗口必须跟随指针平移。松手时核对候选框、间距和桌面。
- WindowSnapSession.swift 开启后只旁听外部左键按下。按住 ⇧ 才读取焦点，临时注册拖动与取消事件。松手后再核对位置，避免覆盖其他平铺操作。
- WindowTiler.swift 沿用前台通知记住两个不同的应用。点击后核对应用、焦点和屏幕。拖动成功后记住按下前的位置。按窗口保存最多 20 个起点，按同次写入的编号匹配双窗还原。
- TilingPanel.swift 单独切换拖动监听。按最近应用顺序预览双窗，点击后才请求写入。网格可框选并保存命名预设，收起后仍能套用。保存无需辅助功能权限，替换和删除需确认。

[Rectangle](https://rectangleapp.com/) 提供边角拖动分屏。[苹果平铺](https://support.apple.com/guide/mac-help/tile-app-windows-mchlef287e5d/mac)已使用 ⌥。这里要求 ⇧，沿用[只读全局监听](https://developer.apple.com/documentation/appkit/nsevent/addglobalmonitorforevents%28matching%3Ahandler%3A%29)，不更改系统设置。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
