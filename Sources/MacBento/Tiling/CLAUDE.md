# Tiling/
> L2 | 父级: [MacBento](../CLAUDE.md)

- WindowTile.swift 统一分屏名称、分组和几何。按窗口交叠面积选屏，以可用区域计算分割线和跨屏位置。
- WindowAccess.swift 只读选屏接受全屏窗口，缺少焦点或权限则返回空。分屏另允许回退同一应用主窗口，核实写权限，跨屏补写并在失败时尝试还原。
- WindowTiler.swift 记住最近的前台应用，执行菜单和快捷键请求。按窗口保存最多 20 个原始位置，手动移动后更新起点。
- TilingPanel.swift 用相同分区算法预览布局。只在点击授权时提示，支持间距和玻璃快捷键入口。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
