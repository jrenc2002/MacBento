# Commands/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

- SystemColorCommand.swift 读取或设置夜览、色温与原彩显示。拒绝设备选择器，写入后核对结果。
- DisplayCommand.swift 保留主屏分辨率快速路径。命令行显式 set 和 MCP 分开分派。
- DisplayRequest.swift 支持鼠标所在屏和硬件标识选择。查询保留离线内建屏，同次查询复用背光报告，写入只允许唯一活动桌面。
- DisplayProperty.swift 按请求读取苹果背光报告、在线状态、显示模式、HDR、硬件水平、DDC、系统与硬件 EDID，输出脚本可用的纯文本。
- DisplayQuery.swift 复用显示器快照与硬件读数。命令行和 MCP 输出相同的 JSON 数据。
- DisplayMCP.swift 按行收发标准输入输出。仅公开 DisplayQuery 定义的查询，不开放写入和网络端口。
- README.md 解释脚本、兼容命令和 MCP 的参数、量纲与限制。

协议依据为 [MCP 生命周期](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle)、[标准输入输出](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports)和[工具协议](https://modelcontextprotocol.io/specification/2025-11-25/server/tools)。
EDID 可能包含设备序列号。只在用户明确查询时返回。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
