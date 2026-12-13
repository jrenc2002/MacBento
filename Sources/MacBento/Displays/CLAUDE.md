# Displays/
> L2 | 父级: [MacBento](../CLAUDE.md)

- ModeFilter.swift 按尺寸、放大率与多选项筛选。精确刷新率只在本次查询内共享格式化文本。无条件时返回原列表。
- ModeInspection.swift 浏览模式或查渲染报告时，按[显示模式](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/display-mode/)时读 [IOKit 标志](https://developer.apple.com/documentation/coregraphics/cgdisplaymode/ioflags)。旧接口会将十位报为八位。只接受模式描述中 BitsPerSample 和已知 RGB 编码相符的位数。同一档位报告冲突时取共有标志，位数不一致则保留未知。
- DisplayMode.swift 保留逻辑和渲染尺寸。格式化刷新率并合并重复项，缩放步进同时核对两档取整误差，保留宽高比与密度类别。
- ScaleLimits.swift 按 UUID 保存桌面宽高上下限。只筛选已有档位，保留范围外的当前模式。关闭时保留边界，清空后移除偏好。
- ScalePresentation.swift 从系统标志逐轴合并原生像素和默认桌面尺寸。以筛选前的档位数决定方向和估算基准。快捷键只使用无冲突的完整尺寸。概览和菜单按每屏偏好显示尺寸或比例。估算值始终带标记。
- DisplayCatalog.swift 区分在线、离线与失效编号。按系统 UUID 标识设备。命令读写和界面共用排序去重后的模式编号。按需在同一轮枚举中汇总渲染报告。单查位深只读当前档。按相同像素与桌面尺寸提取刷新率列表。枚举模式时同时提取缩放基准。仅需要当前桌面时跳过两者。只查主屏时在读取桌面名称、身份与模式前跳过副屏。
- ModeProtection.swift 逐屏存储分辨率、刷新率、旋转与 HDR。后两项由 AdvancedProtection 更新。只接受精确组合。用户确认的模式只更新已保护项。
- ModeRecovery.swift 启用保护后合并桌面与唤醒事件。跳过镜像、睡眠与重复身份。旋转与 HDR 先于显示模式逐项试用，在独立窗口确认。
- ModeTrial.swift XDR 试用期间拒绝切换。持有旧模式，倒计时和保留操作共用连续时钟的同一截止时间。核对身份与读回后才保留。手动保留后记住前后两个模式。自动试用前只撤下该屏的分辨率与刷新率保护。保留画面保护的并行变化。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
