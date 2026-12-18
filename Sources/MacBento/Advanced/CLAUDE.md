# Advanced/
> L2 | 父级: [MacBento](../CLAUDE.md)

- AdvancedDisplayAPI.swift 复用 DisplayCatalog 在线状态与身份，提供 DisplayRecoveryStore 持久化断屏与内建屏记录。为余量检测和只读查询按编号定位桌面。结合 VirtualStore 与厂商编号 0x3C44 强区分实体、虚拟与未知设备。从 CoreDisplay 或唯一匹配的端口读取系统 EDID。单独读取内屏的多语言产品名。核验 MonitorPanel 方法后执行方向、HDR、参考模式和连接请求，并在系统清单漏报断屏时按目标 ID 兜底重连与找回内建屏。自动化须匹配原编号与 UUID。
- LidPolicy.swift 连续两次确认开合。只恢复自己关闭的屏幕，无外屏且单屏开盖黑屏时允许按候选兜底点亮。支持接管持久化断屏并在重检时清除未确认的恢复与唤醒尝试。虚拟屏不接替内屏。原始在线清单仅有内屏且无待办、睡眠或角度显示需求时才允许停读。
- LidModeController.swift 可在菜单栏独立运行。接入工作区时保留同一采样任务与待恢复屏幕。分开保存模拟合盖与无外屏睡眠，断开前持久化目标并在启动、退出及恢复失败后自动重试兜底。启用或存在待恢复状态时订阅整机唤醒、屏幕唤醒和会话激活事件，唤醒后核验内屏退出睡眠。按策略释放传感器。桌面、角度页可见性和偏好变化或手动检测时，复用同一采样循环重新确认角度。
- LidReading.swift 只读苹果内置铰链的三字节角度报告。优先使用角度，保留电源服务原值。传感器缺席且禁用睡眠时，否定标志不能证明开盖。
- BuiltInRecovery.swift 用屏盖位置和屏幕状态区分断开、合盖和镜像。重连前再次核对设备身份。
- DisplayAdjustment.swift 只允许 HDR 与四分之一圈旋转。用同一桌面连续两次读数确认，设备或改值冲突时不再写入。
- AdvancedProtection.swift 与模式保护共用按屏记录。[画面保护](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/configuration-protection/)先恢复旋转，再恢复 HDR。确认后只恢复刚撤下的项目。能力缺失时仍可停用。
- DisplayTrial.swift 协调虚拟屏连接、自动化、画面保护、XDR、传输色彩与手动试用互斥。按类型占用和释放，沿用恢复通知。自动试用前撤下单项，原编号或 UUID 失效时停止还原。复用显示器睡眠请求。核实手动重连和试用结果。持久化手动断开的显示器，在启动、唤醒、忙碌结束及退出时补检恢复，仅在确认在线后清理记录。
- AdvancedPanel.swift 用原生表单呈现能力和错误。传输色彩与候选格式复用同一轮信号读数。分别接入画面保护、模拟合盖与按屏防休眠。仅为理论余量高于标准白色的屏幕显示 EDRProbe。已识别的独立内建 XDR 屏另有色表试用。摄像头区域开关复用模式试用。离线后保留独立确认窗。
- CameraArea.swift 为虚拟屏提供已知面板在摄像头下方的像素高度。核对实体屏原生尺寸、摄像头两侧区域及安全模式。只接受同宽、同密度、同刷新率的唯一配对。
- DisplaySignal.swift 从系统指定的 IOKit 路径读取当前时序。过滤虚拟与不安全的颜色组合。可辨识项另供传输色彩复核。
- SignalMode.swift 按索引读取 SkyLight 选中行。归一两种范围及采样编号。只允许同一传输曲线下可还原的交集，读回两次再允许保留。
- SignalTarget.swift 仅在 macOS 27 的 Apple 芯片上解析四项接口。复用直连驱动与独立桌面核验。应用级配置提交前重查时序、原值和候选。
- SignalTrial.swift 试用独占 DisplayTrial。独立窗口倒计时十五秒。撤销时只还原本次写入的格式。试用结束即释放计时和窗口。
- SignalSection.swift 复用本轮检测的设备路径与时序。显示选中格式、可试用项和限制原因。重检清空待选项。用户确认后才开启试用。

断开前再次检查实体屏。仅在应用生命周期内提交断开操作。
[基础款 M3 的内建屏](https://github.com/waydabber/BetterDisplay/issues/4723) 保持连接，防止无法重新点亮。
切换输出后，以系统读回值为准。不得把提交成功等同于生效。

[摄像头两侧区域](https://developer.apple.com/documentation/appkit/nsscreen/safeareainsets) 随当前桌面而变化。
关闭后仍需依靠原生标志识别面板。原生尺寸取自苹果公布的
[13 英寸 Air](https://support.apple.com/en-us/122209)、[15 英寸 Air](https://support.apple.com/en-us/122210)、
[14 英寸 Pro](https://support.apple.com/en-us/148300) 和 [16 英寸 Pro](https://support.apple.com/en-us/111901)。
配对遵循[完整高度和 16:10 模式](https://betterdisplay.pro/guide/integration/macos-control-center/display-toggles/)。

[连接格式](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/color-mode/) 与渲染位深分开。仅将 DPTimingModeId 用作时序编号。
[IOAV 编码](https://forums.macrumors.com/threads/diy-5k-monitor-success.2253100/page-21?post=32158478) 中，DynamicRange 表示电平范围，EOTF 表示传递曲线。候选评分不证明当前选中状态。

[SkyLight 读数](https://github.com/Evariops/PixelsMatters/blob/ab2881c745f6980d4b2b7fba2fc2e515883fe35c/Sources/Monitors/System/PrivateAPI.swift)给出当前索引。
[应用级提交](https://github.com/nerln/punto/blob/bddc60770aa04ba786d9394eb2242d162c16cc04/Sources/VirtualDisplayBridge/NativeOutputBridge.m)复用系统事务，按值传入四个字。接口未公开。未实测外屏切换。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
