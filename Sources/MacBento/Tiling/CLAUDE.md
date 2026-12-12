# Tiling/
> L2 | 父级: [MacBento](../CLAUDE.md)

- WindowTile.swift 按窗口交叠面积选屏并换算跨屏位置。预设和自选网格共用分割线、间距和余数分配。
- WindowGrid.swift 将本地拖动转换为行列区间。仅限 2 至 12 行和列。执行时再按窗口所在屏幕换算尺寸。
- WindowAccess.swift 只读选屏接受全屏窗口，缺少焦点或权限则返回空。分屏另允许回退同一应用主窗口，核实写权限，跨屏补写并在失败时尝试还原。
- WindowTiler.swift 记住最近的前台应用。网格与预设共用写入和还原路径。按窗口保存最多 20 个原始位置，手动移动后更新起点。
- TilingPanel.swift 预览布局与间距。展开网格后在面板内框选，松手保留选区，点击确认才分屏。只在点击授权时提示。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
