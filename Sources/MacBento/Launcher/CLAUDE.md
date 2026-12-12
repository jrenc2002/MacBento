# Launcher/
> L2 | 父级: [MacBento](../CLAUDE.md)

- LauncherIndex.swift 仅读取应用目录和实用工具目录的直接子包。按包标识去重，预计算名称、拼音和首字母。筛选后同步键盘选择，只持久化收藏标识。
- LauncherPanel.swift 打开页面或手动刷新时在后台建立索引。仅可见行索取图标。算式结果优先于应用选择。
- QuickCalculation.swift 有界解析十进制四则、括号和百分号。全角输入先转半角。显式等号消除日期歧义。
- CalculationCard.swift 首页和启动页共用结果卡片。点击或回车才复制纯文本，修改输入后清空提示。
- LauncherSearchField.swift 把原生搜索框的编辑和方向键转给启动页。输入法组字时保留候选操作。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
