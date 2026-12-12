# Displays/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

- DisplayMode.swift 保留逻辑和渲染尺寸。按刷新率合并重复项，缩放步进保留宽高比和像素密度类别。
- DisplayCatalog.swift 区分在线、离线与失效编号。按系统 UUID 标识设备，按需列出可用模式并预先合并缩放选项。
- ModeTrial.swift 持有旧模式，跨窗口计时。未确认或退出时恢复。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
