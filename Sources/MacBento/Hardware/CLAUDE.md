# Hardware/
> L2 | 父级: [MacBento](../CLAUDE.md)

AppleBacklight.swift: 运行时检查 DisplayServices。自动亮度按设备确认读写。只读报告不从滑块推算尼特。
CombinedBrightness.swift: 按[组合亮度](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/image-adjustments/)切换点换算硬件和软件分量。读取时只对硬件容许半档误差。
BacklightSample.swift: 按屏幕 UUID 记住组合选项。菜单仅读取有效存档，不为未启用的组合亮度探测硬件。组合亮度与系统快捷指令共用半档容差、写入后读回和身份核验。
DDC.swift: 校验地址、长度、控制码和校验和。任意控制码只允许查询，写入限定在已知功能。
DDCCapabilities.swift: 按偏移拼接能力字符串。仅从 VCP 的 60 子项提取输入源，保留设备声明原文。
MonitorConnection.swift: 按硬件标识唯一匹配显示通道和系统端口 EDID。CEC 单独要求唯一外接屏并提取 AV 注册编号。封装 Apple 芯片与 Intel 的总线差异。
MonitorAudio.swift: 按键合并音量步长。MonitorCommand 共享原量程和读回规则。自动化使用绝对百分比与静音开关。静音只接受 1 或 2。
DisplayHardware.swift: 外屏音量键与自动化共用单项读取队列。LevelAdjustment 在同一次排队中按原量程读写。按变化量同步时，写入前复核身份，写入后读回实测差值。快捷指令只访问清醒独立外屏。进入队列后、写入前复核取消状态。切换输入源前后复核 UUID。默认快照只读五项。CEC 复用硬件队列，按任务取消电源请求。整机睡眠前最多等一秒，过期请求不得触发。
CEC.swift: 校验 HDMI 物理地址与已有播放地址。合成音量键、输入和定向电源请求。为直连电视提供 EDID 摘要。先排除旧发送标志。通道确认不推断电视状态。
CECDevice.swift: Apple 芯片上按次读取唯一的 CEC 通道。每帧复核屏幕、完整 EDID、端口与播放地址。电源指令还须核实直连、独立桌面与有效期。系统接口缺失时停用。
CECPowerSession.swift: 按 UUID、EDID 摘要和方向绑定联动授权。只在有规则时订阅整机睡眠和唤醒。睡眠前锁定目标，唤醒一秒后只认本周期原设备。变更授权或退出时取消等待。
CECPowerControls.swift: 外屏页分开确认手动请求和两种联动授权。CECPowerRules 列出已保存的电视，设备离线时也能移除规则。
InputPreset.swift: 以 UUID 隔离输入源存档。保留组内顺序，排除隐藏项。关闭自定后优先使用设备声明。保存和确认切换时复核旧配置，冲突时不写。
InputPresetEditor.swift: 区分手动编号、设备声明与自定列表。仅编辑本屏草稿，保存不切换设备。切换前显示名称、编号及断开画面的提示。
CECControls.swift: 点击后检测可用通道。仅直连独立外屏显示电源控制。开启联动前复核本次连接。桌面变化或离页时清空检测结果。
HardwarePanel.swift: 外接屏的 CEC 检测与 DDC 读数分开。背光快捷键触发刷新。外屏音量键直接更新已读回的单项。按设备能力展示自动亮度、环境光和尼特读数。亮度、音量和对比度可分组同步。读到当前输入源后才挂载列表与编辑器。

[自定输入源](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/ddc/)按编号命名并分为四组。隐藏和分组只影响列表。写入沿用标准控制码 0x60。

[HDMI-CEC](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/hdmi-cec-and-displaylink/) 使用电视遥控键和一级输入地址。苹果列出的[转接器](https://support.apple.com/en-us/108928)要求 macOS 14.4 或以上。
[通道寄存器](https://github.com/torvalds/linux/blob/master/include/drm/display/drm_dp.h#L1135-L1182)与[消息编号](https://codebrowser.dev/linux/linux/include/uapi/linux/cec.h.html)遵循 CEC 协议。只对发送缓冲、发送触发和发送标志写入。
[MacTV](https://github.com/pengchujin/MacTV/blob/main/Sources/CECCore/NativeCEC.swift) 与 [TV Volume Keys](https://github.com/PengboQin/tv-volume-keys/blob/main/Sources/CECTransport.swift) 记录了非公开接口。这里不改通道开关或地址。唤醒与待机只向电视逻辑地址 0 发送单帧。
[整机睡眠](https://developer.apple.com/documentation/appkit/nsworkspace/willsleepnotification)和[整机唤醒](https://developer.apple.com/documentation/appkit/nsworkspace/didwakenotification)由工作区通知中心提供。屏幕熄灭、重新连接和模拟合盖不触发电视电源联动。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
