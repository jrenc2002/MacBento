# Commands/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

- DisplayCommand.swift 主屏分辨率查询直接读取当前模式。仅显式 set 能写硬件，按编号或 UUID 定位唯一屏幕。
- DisplayQuery.swift 复用显示器快照与硬件读数。命令行和 MCP 输出相同的 JSON 数据。
- DisplayMCP.swift 按行收发标准输入输出。仅公开 DisplayQuery 定义的查询，不开放写入和网络端口。

协议依据为 [MCP 生命周期](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle)、[标准输入输出](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports)和[工具协议](https://modelcontextprotocol.io/specification/2025-11-25/server/tools)。
EDID 可能包含设备序列号。只在用户明确查询时返回。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
