# Launcher/
> L2 | 父级: [MacBento](../CLAUDE.md)

- LauncherIndex.swift 仅读取应用目录和实用工具目录的直接子包。按包标识去重，预计算名称、拼音和首字母。筛选后同步键盘选择，只持久化收藏标识。
- LauncherPanel.swift 打开页面或手动刷新时在后台建立索引。仅可见行索取图标。有算式、单位或时间结果时，回车复制默认值。
- QuickCalculation.swift 先限长并转半角。CalculationResult 区分算式、单位和时间。显式等号消除日期歧义。像素仅允许乘除比例。
- UnitConversion.swift 输入明确方向后才匹配中英文单位。按量纲换算长度、面积、质量、温度、容量与数据量。大小写区分位和字节。小数最多保留十位，前导零另计。
- TimeConversion.swift 仅在「时间」「时间戳」「time」「unix」后接空格时解析。整数毫秒连接本地时间、UTC 和 Unix 秒。日历拒绝不存在或重复的本地时间，显式偏移量消除歧义。历史时区保留秒级偏移。
- CalculationCard.swift 首页和启动页共用结果卡片。时间四行可分别点击复制。回车默认把时间戳转本地，日期转整数秒或毫秒。修改输入后清空提示。
- LauncherSearchField.swift 以原生搜索框接收应用名、算式、单位或时间。方向键转给启动页。输入法组字时保留候选操作。

[NIST 长度、质量与容量](https://www.nist.gov/system/files/documents/2024/01/14/NIST%20HB%2044%202024%20Appendix%20C%20General%20Tables%20of%20Units%20of%20Measurement.pdf)给出英寸、磅与美制加仑基准。[温标](https://www.nist.gov/pml/owm/si-units-temperature)以绝对零度对齐。[数据量](https://physics.nist.gov/cuu/Units/binary.html)区分十进制与二进制前缀。

[uTools 编码小助手](https://www.u-tools.cn/plugins/detail/%E7%BC%96%E7%A0%81%E5%B0%8F%E5%8A%A9%E6%89%8B/)和 [Raycast Unix Timestamp](https://www.raycast.com/destiner/unix-timestamp)提供双向转换用例。时间戳起点遵循 [Foundation Date](https://developer.apple.com/documentation/foundation/date)。无单位时，1 至 10 位按秒，13 位按毫秒。其他位数须注明 s 或 ms。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
