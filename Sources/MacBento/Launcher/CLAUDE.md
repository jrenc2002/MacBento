# Launcher/
> L2 | 父级: [MacBento](../CLAUDE.md)

- LauncherIndex.swift 仅读取应用目录和实用工具目录的直接子包。按包标识去重，预计算名称、拼音和首字母。筛选后同步键盘选择，只持久化收藏标识。
- LauncherPanel.swift 打开页面或手动刷新时在后台建立索引。可见行向系统索取图标。用户选择后才打开应用或在访达中定位。
- LauncherSearchField.swift 把原生搜索框的编辑和方向键转给启动页。输入法组字时保留候选操作。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
