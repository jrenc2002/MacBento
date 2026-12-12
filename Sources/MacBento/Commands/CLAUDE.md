# Commands/
> L2 | 父级: [MacBento](../CLAUDE.md)

- SystemColorCommand.swift 读取或设置夜览、色温与原彩显示。拒绝设备选择器，写入后核对结果。
- LidCommand.swift 从同一份合盖快照输出角度、判定结果及电源标志。缺测时保留未知，不推断开盖。
- DisplayCommand.swift 保留主屏分辨率快速路径。独立分派缩放预览、合盖诊断、全局配置、命令行写入和只读 MCP。
- ScalingCommand.swift 用 ScalingTarget 查询面板和同型号桌面。把脚本 JSON 转为 ScalingPlan，只向标准输出交付 XML，不提供安装入口。
- DisplayRequest.swift 按系统判定的类型、桌面和硬件条件取交集。离线内建屏仍可查身份。单次写入只接受一台活动桌面的一项硬件值或一组模式条件。
- ModeCommand.swift 对照 DisplayCatalog 精确选取逻辑尺寸、HiDPI 和固定刷新率。写入和恢复前核对身份，读回不符时复用原模式对象。
- DisplayLevel.swift 将 min、max 和 offset 转换为硬件比例，按量程起点区分绝对值和增量。
- DisplayProperty.swift 按需读取当前配置地址、参考模式、背光、在线状态、显示模式、HDR、DDC 和双来源 EDID。只为身份一致的在线屏幕读取睡眠状态。
- DisplayQuery.swift 复用显示器快照与硬件读数。命令行和 MCP 输出相同的 JSON 数据。
- DisplayMCP.swift 按行收发标准输入输出。仅公开 DisplayQuery 定义的查询，不开放写入和网络端口。
- README.md 解释脚本、缩放方案 JSON、兼容命令和 MCP 的参数、量纲与限制。

协议依据为 [MCP 生命周期](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle)、[标准输入输出](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports)和[工具协议](https://modelcontextprotocol.io/specification/2025-11-25/server/tools)。
EDID 可能包含设备序列号。只在用户明确查询时返回。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
