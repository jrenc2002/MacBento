# Audio/
> L2 | 父级: [MacBento](../CLAUDE.md)

CoreAudioOutput.swift: 读取稳定的设备标识，排除内部回放设备。封装属性和通知，切换媒体默认设备。
SoftwareAudioSession.swift: 按输出标识绑定私有音频流，排除本进程和带物理输入的设备。核对时钟、采样率和缓冲格式，异常时释放资源。
SoftwareAudioRack.swift: 每个输出持有独立会话。区分手动停止、系统睡眠和失败。只恢复系统睡眠暂停的会话。
AudioProfile.swift: 按稳定标识保存用户参数。把音量曲线、双组均衡器和动态调节合成 AudioDSP 参数，排除样本和授权状态。
AudioRouting.swift: 分开选择音量与静音来源。软件会话失败时保留选择，避免改写未选中的设备控制。
VolumeMapping.swift: 分段换算硬件和软件音量。重叠区以切换点为中心。硬件读数与软件位置不匹配时返回未知。
AudioController.swift: 默认设备决定菜单和按键的目标。软件会话保留在原设备，设备标识失效时停止。
AudioPanel.swift: 原生声音面板与音量滑块。无法读取时显示原因，外接屏硬件控制留给 Hardware。

[系统音频流](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps)要求 macOS 14.2 及以上。只有启动私有回放时才请求系统音频权限。
[软件音频](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/software-audio/)和[组合音量](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/device-control/combined-audio/)分别定义调音选项和音量映射的对照范围。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
