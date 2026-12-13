# Hardware/
> L2 | 父级: [MacBento](../CLAUDE.md)

AppleBacklight.swift: 运行时检查 DisplayServices。自动亮度按设备确认读写。只读报告不从滑块推算尼特。
CombinedBrightness.swift: 按[组合亮度](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/image-adjustments/)切换点换算硬件和软件分量。读取时只对硬件容许半档误差。
BacklightSample.swift: 按屏幕 UUID 记住组合选项。菜单仅读取有效存档，不为未启用的组合亮度探测硬件。组合亮度与系统快捷指令共用半档容差、写入后读回和身份核验。
DDC.swift: 校验地址、长度、控制码和校验和。任意控制码只允许查询，写入限定在已知功能。
DDCCapabilities.swift: 按偏移拼接能力字符串。仅从 VCP 的 60 子项提取输入源，保留设备声明原文。
MonitorConnection.swift: 按硬件标识唯一匹配显示通道和系统端口 EDID。CEC 单独要求唯一外接屏并提取 AV 注册编号。封装 Apple 芯片与 Intel 的总线差异。
MonitorAudio.swift: 以设备量程合并步长。静音只接受 1 或 2。读写前后核对屏幕，结果以读回为准。
DisplayHardware.swift: 外屏音量键只在清醒的实体屏上读写单项。在串行队列中核实在线状态与指定身份。切换输入源前后围绕当前值读取复核 UUID。按硬件量程报告误差。默认快照只读五项，亮度报告、能力声明、RGB 增益、黑电平与 CEC 均按需查询。
CEC.swift: 校验 HDMI 物理地址与已有播放地址。合成音量键按下、松开及输入请求。先排除旧发送标志。通道确认不推断电视状态。
CECDevice.swift: Apple 芯片上按次读取唯一的 CEC 通道。每帧复核屏幕、完整 EDID、端口与播放地址。系统接口缺失时停用。
InputPreset.swift: 以 UUID 隔离输入源存档。保留组内顺序，排除隐藏项。关闭自定后优先使用设备声明。保存和确认切换时复核旧配置，冲突时不写。
InputPresetEditor.swift: 区分手动编号、设备声明与自定列表。仅编辑本屏草稿，保存不切换设备。切换前显示名称、编号及断开画面的提示。
CECControls.swift: 点击后检测可用通道。展示 Mac 连接位置、按键与需确认的电视输入。桌面变化或离页时清空检测结果。
HardwarePanel.swift: 外接屏的 CEC 检测与 DDC 读数分开。背光快捷键触发刷新。外屏音量键直接更新已读回的单项。按设备能力展示自动亮度、环境光和尼特读数。亮度、音量和对比度可分组同步。读到当前输入源后才挂载列表与编辑器。

[自定输入源](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/ddc/)按编号命名并分为四组。隐藏和分组只影响列表。写入沿用标准控制码 0x60。

[HDMI-CEC](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/hdmi-cec-and-displaylink/) 使用电视遥控键和一级输入地址。苹果列出的[转接器](https://support.apple.com/en-us/108928)要求 macOS 14.4 或以上。
[通道寄存器](https://github.com/torvalds/linux/blob/master/include/drm/display/drm_dp.h#L1135-L1182)与[消息编号](https://codebrowser.dev/linux/linux/include/uapi/linux/cec.h.html)遵循 CEC 协议。只对发送缓冲、发送触发和发送标志写入。
[MacTV](https://github.com/pengchujin/MacTV/blob/main/Sources/CECCore/NativeCEC.swift) 与 [TV Volume Keys](https://github.com/PengboQin/tv-volume-keys/blob/main/Sources/CECTransport.swift) 记录了非公开接口。这里不改通道开关或地址，不请求唤醒与待机。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
