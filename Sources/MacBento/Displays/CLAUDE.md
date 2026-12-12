# Displays/
> L2 | 父级: [MacBento](../CLAUDE.md)

- DisplayMode.swift 保留逻辑和渲染尺寸。格式化刷新率并合并重复项，缩放步进同时核对两档取整误差，保留宽高比与密度类别。
- ScalePresentation.swift 从系统标志合并原生与默认宽度。概览和菜单按每屏偏好显示尺寸或比例。估算值始终带标记。
- DisplayCatalog.swift 区分在线、离线与失效编号。按系统 UUID 标识设备，枚举模式时同时提取缩放基准。仅需要当前桌面时跳过两者。
- ModeProtection.swift 逐屏保存分辨率和刷新率。只接受精确组合。用户确认的模式只更新已保护项。
- ModeRecovery.swift 启用保护后合并桌面与唤醒事件。跳过镜像、睡眠与重复身份。逐屏试用，在独立窗口确认。
- ModeTrial.swift 持有旧模式，倒计时和保留操作共用连续时钟的同一截止时间。核对身份与读回后才保留。自动试用前撤下该屏保护，确认后重新启用。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
