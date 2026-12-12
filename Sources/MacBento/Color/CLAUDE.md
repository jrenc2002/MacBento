# Color/
> L2 | 父级: [MacBento](../CLAUDE.md)

ColorController.swift: 离线清理会话。暂停调色保留亮度。截屏仅隐藏遮罩，结束后按现有会话恢复。收藏和新 ICC 共用 15 秒试用，超时或退出按设备 UUID 撤回。
ToneCurve.swift: 分开保存调色参数和生效值。以原始曲线合成色温、对比度、伽马和通道增益，隔离 CoreGraphics 读写。
DisplayProfile.swift: 提供当前文件地址及已安装的 RGB 显示配置。撤回前解析路径别名，保留用户另选的配置。
ProfileFavorites.swift: 按设备 UUID 保存五个收藏位，供界面与命令行共用。失效路径可替换或清除。
RetouchProfile.swift: 复用串流的 StreamCube。以矩阵 RGB 配置为基准生成 ICC 双向查找表，ColorSync 离线验证。
SystemColor.swift: 按运行时签名串行读写系统夜览和原彩显示。无法读取时返回未知，写后重新读取。
SystemColorSection.swift: 原生控件独立于分组。按需刷新可用选项，不轮询系统设置。
ColorPanel.swift: 区分分组调节、单屏暂停与全局设置。接收系统配置变化，提供收藏、试用和另存 ICC。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
