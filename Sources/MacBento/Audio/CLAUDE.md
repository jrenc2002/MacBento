# Audio/
> L2 | 父级: [MacBento](../CLAUDE.md)

CoreAudioOutput.swift: 读取稳定的设备标识，排除内部回放设备。按需查询默认输出名称，前后复核设备编号。封装属性和通知，切换媒体默认设备。
SoftwareAudioSession.swift: 按输出标识绑定私有音频流，排除本进程和带物理输入的设备。核对时钟、采样率和缓冲格式，异常时释放资源。
SoftwareAudioRack.swift: 各输出独立报告监听需求。启动和睡眠暂停时保留监听，故障时只保留路由。启动中断则释放返回的会话。
AudioProfile.swift: 按稳定标识保存用户参数。把音量曲线、双组均衡器和动态调节合成 AudioDSP 参数，排除样本和授权状态。
AudioRouting.swift: 分开选择音量与静音来源。软件会话失败时保留选择，避免改写未选中的设备控制。
VolumeMapping.swift: 分段换算硬件和软件音量。重叠区以切换点为中心。硬件读数与软件位置不匹配时返回未知。
AudioController.swift: AudioDemand 汇总菜单、窗口与音效需求。首次订阅后枚举输出，最后一个使用者离开时释放通知。按键只核实当前设备身份并重读音量。设备标识失效时停止原会话。
AudioPanel.swift: 声音页与调音单独立报告可见性。分开默认输出和调音目标。显示主音量来源、可选分量和设备状态。
AudioMixer.swift: 在用户确认后启停会话。切换音量来源与组合参数。只有电平页可见时读取计量。
AudioTuningControls.swift: 通过共用数值控件调节声道、双组均衡器、滤波与动态参数。隐藏时保留设置。

[系统音频流](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps)要求 macOS 14.2 及以上。只有启动私有回放时才请求系统音频权限。
[软件音频](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/software-audio/)和[组合音量](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/combined-audio/)分别定义调音选项和音量映射的对照范围。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
