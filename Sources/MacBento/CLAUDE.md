# MacBento/
> L2 | 父级: [Sources](../CLAUDE.md)

- [Tiling/](Tiling/CLAUDE.md) 按窗口覆盖面积选择可用桌面，按内置布局或命名网格选区计算分屏和跨屏位置。
- [Launcher/](Launcher/CLAUDE.md) 按名称、拼音和首字母检索应用。与工具首页共用十进制计算。仅收藏标识落盘。
- [Pixel/](Pixel/CLAUDE.md) 接收系统取色器或手填色值，转换 sRGB 格式。按需比较文字与背景对比度。最近颜色只保存在内存中。
- [Power/](Power/CLAUDE.md) 按需读取内建电池与系统热状态。合并临时、全局和按屏防休眠请求。电池页和可选的上下限提醒共用一个系统事件源。仅打开详情页和手动刷新时读取容量、电流与功率。
- [Activity/](Activity/CLAUDE.md) 只为可见的活动监控页采集进程负载与磁盘速率、整机内存和网络读数。隐藏后清空快照。向声音页、铰链角度行和 HDR 检测提供窗口可见性。
- [Capture/](Capture/CLAUDE.md) 关闭菜单并暂时隐藏主窗口后调用系统截屏工具。直接录屏可显示鼠标点击。面板可单次录入麦克风并核验音轨。按需缩小截图或本地图片并置顶。
- [Images/](Images/CLAUDE.md) 按需逐张转换本机图片。复用 Capture 的文件与像素上限。只在用户指定的目录发布不重名的副本。
- [TextScan/](TextScan/CLAUDE.md) 提供纯文本整理、图片文字识别和二维码。仅在主动粘贴时读取剪贴板。离页取消任务并释放结果。

- [Displays/](Displays/CLAUDE.md) 枚举显示器、模式与缩放基准。窗口、菜单与缩放键共用可选范围。窗口与菜单使用同一比例基准。按屏保护精确分辨率和刷新率，未确认自动还原并停用。保留手动切换历史供往返试用。
- [Groups/](Groups/CLAUDE.md) 按在线条件与调节来源同步多屏，匹配界面物理尺寸。

- [Streaming/](Streaming/CLAUDE.md) 按采集请求共享画面，支持多路输出、窗口组、选区裁剪、像素映射、命名画面预设和浮窗恢复。

- [Hardware/](Hardware/CLAUDE.md) 按设备身份匹配外接屏并实现硬件控制协议。按屏幕保存输入源与分组。按需检测唯一 HDMI-CEC 通道并发送电视遥控键。

- [Audio/](Audio/CLAUDE.md) 可见页面与音效按需监听设备。快捷键只请求一次读数。主音量与静音分别选择来源。音频样本仅在本机回调中传递。

- [Layout/](Layout/CLAUDE.md) 在草稿中预览网格吸附与边缘对齐。按需显示编号。支持镜像、主屏切换和布局恢复。

- [Color/](Color/CLAUDE.md) 按屏调光、制作 ICC，独立调节系统夜览与原彩显示。色彩收藏支持按位或循环试用，独立窗口确认。按需绘制亮点，记录三秒内的 HDR 余量峰值。

- [Virtual/](Virtual/CLAUDE.md) 按实体屏在线条件连接虚拟屏，保留手动控制。

- [Diagnostics/](Diagnostics/CLAUDE.md) 对照两份 EDID，解码音频和色彩。按实体屏型号生成缩放配置。区分草稿和已安装尺寸，分开执行核验、导出与授权写入。

- [Shortcuts/](Shortcuts/CLAUDE.md) 编辑菜单布局，注册全局快捷键。按系统标志或独立收藏位试用显示模式。向苹果快捷指令提供按屏动作、系统调色、铰链与电量读数。

- [Advanced/](Advanced/CLAUDE.md) 按需读取铰链，按外屏状态模拟合盖。控制 HDR、旋转和连接。

- [Network/](Network/CLAUDE.md) 加入局域网接收机和电视的手动控制。

- DisplayApp.swift 分派无窗口命令。模拟合盖、防休眠和电量提醒可各自独立启动。桌面变化由应用委托通知控制器或工作区。注册快捷键前先安装主菜单。按需创建主窗口，退出时只还原已加载的临时状态。
- [Interface/](Interface/CLAUDE.md) 侧栏和首页共用可搜索的工具索引。定义单屏概览与跨窗口共享状态。左键菜单只读取可见控件需要的设备数据。按屏载入色彩收藏和自定输入源。

- [Commands/](Commands/CLAUDE.md) 命令行支持系统色彩、单屏硬件读写和模式切换。按内屏和外屏的产品名筛选，查询镜像组、全局位置和系统余量。核验已安装缩放尺寸并导出 XML。本地 MCP 仅接收只读查询。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
