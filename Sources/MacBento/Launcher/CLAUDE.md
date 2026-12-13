# Launcher/
> L2 | 父级: [MacBento](../CLAUDE.md)

- LauncherIndex.swift 仅读取应用目录和实用工具目录的直接子包。按包标识去重，预计算名称、拼音和首字母。筛选后同步键盘选择，只持久化收藏标识。
- LauncherPanel.swift 打开页面或手动刷新时在后台建立索引。仅可见行索取图标。算式与单位换算结果优先于应用选择。
- QuickCalculation.swift 有界解析十进制四则、括号和百分号。全角输入先转半角。显式等号消除日期歧义。像素仅允许乘除比例。
- UnitConversion.swift 输入明确方向后才匹配中英文单位。按量纲换算长度、面积、质量、温度、容量与数据量。大小写区分位和字节。小数最多保留十位，前导零另计。
- CalculationCard.swift 首页和启动页共用结果卡片。点击或回车才复制含目标单位的完整文本，修改输入后清空提示。
- LauncherSearchField.swift 以原生搜索框接收应用名、算式或换算。方向键转给启动页。输入法组字时保留候选操作。

[NIST 长度、质量与容量](https://www.nist.gov/system/files/documents/2024/01/14/NIST%20HB%2044%202024%20Appendix%20C%20General%20Tables%20of%20Units%20of%20Measurement.pdf)给出英寸、磅与美制加仑基准。[温标](https://www.nist.gov/pml/owm/si-units-temperature)以绝对零度对齐。[数据量](https://physics.nist.gov/cuu/Units/binary.html)区分十进制与二进制前缀。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
