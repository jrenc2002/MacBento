# Displays/
> L2 | 父级: [MacBento](../CLAUDE.md)

- DisplayMode.swift 保留逻辑和渲染尺寸。按刷新率合并重复项，缩放步进同时核对两档取整误差，保留宽高比与密度类别。
- ScalePresentation.swift 从系统标志合并原生与默认宽度。概览和菜单按每屏偏好显示尺寸或比例。估算值始终带标记。
- DisplayCatalog.swift 区分在线、离线与失效编号。按系统 UUID 标识设备，枚举模式时同时提取缩放基准。仅需要当前桌面时跳过两者。
- ModeProtection.swift 逐屏保存分辨率和刷新率。只接受精确组合。用户确认的模式只更新已保护项。
- ModeTrial.swift 持有旧模式，跨窗口计时。未确认或退出时恢复。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
