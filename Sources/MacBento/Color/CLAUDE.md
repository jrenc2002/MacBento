# Color/
> L2 | 父级: [MacBento](../CLAUDE.md)

ColorController.swift: 界面和快捷指令共用按需创建的会话。未启动工作区时也可在退出前恢复。单屏预设复核独立桌面，先写曲线再更新遮罩。更改参数、暂停、切换 ICC 或断开时清除撤销点。截屏仅隐藏遮罩。收藏和新 ICC 共用 15 秒期限，超时或退出按原 UUID 撤回。
ColorPreset.swift: 按 UUID 保存至多 32 条软件调光和调色参数。改写前复核原记录。校验目标与撤销值，存档损坏时保留原始数据。
ColorPresetSection.swift: 色彩页按需读取预设。重名替换与删除需确认。应用与撤销只写单屏，不联动分组，不改暂停开关。
ProfileQuick.swift: 在五个收藏位中选取指定或相邻配置。循环跳过失效、重复和当前项。独立确认窗和色彩页共享试用动作。还原时保留用户另选的配置。
ToneCurve.swift: 预设与滑块共用软件调色范围。以原始采样合成整体与分通道曲线。伽马相乘，高光与阴影分别相加限幅，最后应用对比度、色温与增益。
DisplayProfile.swift: 为快捷试用从同一份系统记录取出配置和文件地址。枚举已安装的 RGB 显示配置。撤回前解析路径别名，保留用户另选的配置。
ProfileFavorites.swift: 按设备 UUID 保存五个收藏位，供界面与命令行共用。失效路径可替换或清除。
RetouchProfile.swift: 复用串流的 StreamCube。以矩阵 RGB 配置为基准生成 ICC 双向查找表，ColorSync 离线验证。
SystemColor.swift: 按运行时签名串行读写系统夜览和原彩显示。无法读取时返回未知，写后重新读取。
SystemColorSection.swift: 原生控件独立于分组。按需刷新可用选项，不轮询系统设置。
ColorPanel.swift: 用当页屏幕身份绑定预设。按通道选择参数路径，共用分组同步与单屏暂停。接收系统配置变化。提供收藏、试用和另存 ICC，与独立确认窗复用倒计时按钮。
EDRProbe.swift: 高级页点击后才启动三秒采样。逐次核对目标身份、桌面、模式与唤醒状态。取消、失焦或离页立即关闭亮点。
EDRSurface.swift: 检测期间使用浮点 Metal 图层提交一帧亮点。窗口不接收鼠标，不读取桌面内容。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
