# Packaging/
> L2 | 父级: [项目地图](../CLAUDE.md)

- check-sdk.sh 用 vtool 逐架构核对最低部署版本和本机 SDK。供打包和同一工具链复验使用。
- build.sh 分开传递兼容下限和 SDK 版本。默认生成当前架构的发布包，--universal 合并两种架构。只精简发布副本的符号。核验各架构签名并写入摘要。
- intents.sh 从 SwiftPM 发布常量提取原生快捷指令。校验十九项动作可见后再交给签名步骤。缺少工具时提示限制。
- Info.plist 使用 MacBento 展示名，沿用旧版标识。区分软件音效与系统声音录屏，说明单次麦克风录音和局域网访问用途，明文例外限定在私网。
- Icon.swift 使用 AppKit 在构建时绘制 MacBento 的三格图标。
- MacBento.png 为首页提供同一套图标的 256 像素预览。
- FineScaling.png 用示例 4K 面板展示相邻放大率的桌面尺寸和可用模式。
- SignalFormat.png 展示模拟外屏的传输色彩和试用时限。
- SystemAudio.png 展示本次录入系统声音的选项和采集范围。
- ProcessDetail.png 展示模拟进程的资源、线程和父子关系。
- WindowSnap.png 展示拖动分屏的默认状态和取消手势。
- UnitConversion.png 展示搜索框换算 27 英寸的结果。
- PictureProtection.png 展示示例屏幕的旋转和 HDR 选项。
- XDRTrial.png 用模拟屏幕展示亮度试用的增益和时限。
- RegionText.png 展示屏幕文字识别入口和单帧说明。仅供 README 使用。
- RegionQR.png 展示二维码识别入口。仅供 README 使用。
- ImagePalette.png 用本项目图标展示9 × 9 放大网格和五个主色。仅供 README 使用。
- TVPower.png 展示手动电源请求和默认关闭的两项联动。仅供 README 使用。
- MenuLayout.png 展示系统图标与十二项可见性选项。仅供 README 使用。
- GridPresets.png 展示网格选区和三条示例预设。仅供 README 使用。
- DiskRates.png 以合成进程展示读出速率排序。仅供 README 使用。
- Arrangement.png 用两个示例桌面展示网格、主屏和布局预设。
- ResolutionSlots.png 展示五个按屏指定的分辨率收藏位。
- DisplayBadge.png 展示桌面编号与镜像副屏编号。
- TVRemote.png 用模拟物理地址展示音量键和电视输入选项。
- ImageExport.png 展示本机构建提供的图片格式和缩小选项。
- VolumeTarget.png 展示亮度跟随鼠标、声音匹配同名外屏的独立选择。
- CaptureDisplay.png 以第二块示例屏幕展示整屏目标和菜单范围。
- SleepRequests.png 展示三种示例防休眠请求。进程名称、编号与请求均为模拟数据。
- ColorPresets.png 以两条本地示例展示单屏色彩预设和当前参数。
- WindowPair.png 以两款示例应用展示排列、交换和成对还原。
- BatteryAlerts.png 以模拟电池会话展示两项默认关闭的提醒。
- ScaleLimits.png 展示已展开的滑块与快捷键范围。示例只限定宽度。
- MediaKeys.png 展示顶排亮度、音量和静音键默认交由系统接收。
- Tiling.png 展示网格选区、分屏布局与窗口间距。仅供 README 使用。
- Scale.png 用模拟 4K 面板展示界面放大率和等比例档位。
- ScalingAudit.png 用示例配置展示 HiDPI 与标准模式的核验结果。
- Activity.png 用模拟进程和读数展示活动监控。仅供 README 使用。
- Contrast.png 用蓝白示例展示 WCAG 2.2 文字对比度。仅供 README 使用。
- Recording.png 展示截屏、图片置顶、录屏倒计时和单次麦克风选项。
- QuickMenu.png 用示例显示器展示展开菜单的色彩收藏与输入源入口。
- Inputs.png 用示例接口展示输入源名称、图标、顺序与分组。
- ProfilePreview.png 展示色彩配置的限时确认与恢复操作。
- Awake.png 展示防休眠默认状态与可选时长。
- Pin.png 使用 Scale.png 演示置顶图片的透明度与复制操作。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
