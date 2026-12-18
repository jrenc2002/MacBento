# MacBentoTests/
> L2 | 父级: [Tests](../CLAUDE.md)

- ToolSurfaceTests.swift 只截取本进程的离屏窗口。核对系统合成后首页与截录屏按钮标题的可读性。
- TilingStepTests.swift 用内存窗口验证三种步长、四向微移、贴边缩放、越界保护、原位复核和连续还原。
- WindowSnapBindingTests.swift 以合成跨屏手势验证八区映射、关闭、预设替换与删除、拖动期间变更和异常存档保护。
- WindowSnapTests.swift 用合成指针和窗口核对边角、跨屏、修饰键、误触、拖动取消与原位还原。
- WindowPairTests.swift 用内存窗口验证双窗分割、交换、快捷键、写入预检、第二窗失败时撤回第一窗与成对还原。
- WindowTileTests.swift 验证负坐标、半屏和三等分余数、跨屏比例、间距与离屏保护。
- WindowPresetTests.swift 验证命名网格的相对坐标、跨屏尺寸、容量、替换冲突和损坏保护。
- WindowGridTests.swift 验证反向框选、单格选取、边界、共享间距、跨屏和连续分屏还原。
- WindowHistoryTests.swift 验证连续分屏、手动移动、窗口隔离与历史容量。
- WindowAccessTests.swift 用模拟窗口验证全屏只读、焦点选屏、可写性、跨屏限宽、最小尺寸、回读和失败还原。
- LauncherTests.swift 以临时应用包验证扫描范围、去重、拼音排序、收藏和按键选择。
- UnitConversionTests.swift 验证单位维度、绝对零度、位与字节、换算精度、像素与普通搜索歧义。
- TimeConversionTests.swift 核对中英文时间命令、秒和毫秒、时区、夏令时歧义及回车复制值。
- QuickCalculationTests.swift 覆盖十进制精度、优先级、负数、全角、百分号、日期歧义和超限输入。
- ContrastTests.swift 验证相对亮度、两色交换、最近两色与四项门槛，临界值不先舍入。
- ImagePaletteTests.swift 以合成图片核对方向、坐标、半透明像素、主色权重与离页取消。
- ColorSwatchTests.swift 验证开发者格式、全部八位分量往返、常用色与历史隔离、重名拒绝、容量、过期删除及损坏保护。
- PixelTests.swift 验证 HEX、RGB、HSL 换算、异常输入、八位量化及最近颜色去重。
- SleepAssertionTests.swift 验证有效电源请求的归类、计数、空结果和隐私字段过滤。
- BatteryVisibilityTests.swift 在离屏窗口挂载完整电池页，模拟可见性变化，检查按需订阅与释放。
- BatteryAlertTests.swift 离屏核对两行阈值控件高度。用模拟投递和供电变化核对按需订阅、上下限、首次基线、波动、缺测和权限失效。
- BatteryTrendTests.swift 用模拟电压、电流和连续时钟核对功率方向、独立缺测、时间缺口、十分钟上限及采样会话按需释放。
- PowerDetailTests.swift 验证容量来源、比例、带符号电流、功率方向及读数冲突时的缺测提示。
- AwakeSessionTests.swift 用内存电源句柄验证默认不申请、限时取消、全局和按屏重叠、身份重复、错误恢复、菜单与退出。
- InputPresetTests.swift 验证十进制和十六进制编号、手动与声明列表、分组和隐藏、按屏保存、冲突及过期确认。
- PowerTests.swift 验证内建电池筛选、容量换算、充放电估时与缺测显示。
- DiskActivityTests.swift 用合成计数验证每进程只读一次、时基换算、编号复用、溢出与缺测排序、暂停恢复和隐藏清空。
- ProcessTrendTests.swift 用合成进程核对重复帧、暂停、离页清空、编号复用、缺测和 30 帧峰值上限。
- ActivityDetailTests.swift 核对单行内存步长、详情按需读取、启动时刻、缺测和子进程上限。
- ActivityCostTests.swift 用合成进程核对采样器至多 16 字节、每行至多 64 字节、缺测后的快照预留与恢复、读写速率缺测与零、按可读数量缩容和整批替换。
- ProcessMeterTests.swift 验证多核百分比、进程编号复用、重复编号读取失败、批量退出后的容量与存活进程的连续读数。
- SystemMeterTests.swift 验证 CPU 回绕、内存页口径、多网卡速率、接口筛选和重置。
- ActivityNavigationTests.swift 复核同帧父子进程跳转、暂停返回、编号复用和历史上限。
- ActivitySessionTests.swift 用内存采样器验证按需启动、暂停、隐藏释放、历史长度与进程排序。
- QRCodeTests.swift 用内存图片验证整格黑白像素、白边、容量、中文与网址往返、多码识别和取消。
- TextCodecTests.swift 核对 JSON 数字与同名键保留、错误位置、URL 组件和标准 Base64 严格往返、容量上限、取消与过期复制。
- PlainTextTests.swift 用假剪贴板验证纯文本粘贴与复制。覆盖组合字符、混合换行、长文、过期结果与取消。
- ScreenTextTests.swift 用合成桌面和内存二维码验证坐标、采集上限、取消、互斥、权限和换屏拦截。
- TextScanTests.swift 使用内存合成图验证方向、下采样、中英文识别、无效输入及取消。
- RecordingOptionTests.swift 用模拟权限与输入核对单次录音、点击标记、取消、默认输入切换和音轨告警。
- CaptureCropTests.swift 用合成图片核对反向框选、小数画布的边界、连续裁剪、撤销重做和导出像素对齐。
- AnnotationLabelTests.swift 用合成图片核对中文文字、单击编号、撤销分支、字形方向、黑白对比和边界缩放。
- AnnotationTests.swift 用合成图片核对方向、实心遮盖、标注坐标、撤销重做、文件变更和另存保护。
- PinnedCaptureTests.swift 用合成图片和离屏窗口核对文件身份、方向、尺寸上限、复制预览、关闭释放与取消。
- RecordingQualityTests.swift 验证横竖屏和选区缩放、帧率、默认路径与单次音源隔离。
- SystemRecordingTests.swift 用模拟双屏和乱序回调核对默认画质、系统声音、麦克风隔离、选区、倒计时、超时及封装顺序。
- CaptureDisplayTests.swift 验证主副屏选取、负坐标、镜像、倒计时中断、非整屏隔离及菜单默认值。
- CaptureTests.swift 验证格式、主屏指针、窗口阴影、无声录屏时限与系统工具栏隔离。覆盖调光遮罩恢复、取消、选区和同名保护。

- ScaleLimitsTests.swift 验证四个逻辑边界、越界当前项、单位方向、单步与连按、分屏保存和损坏配置。
- ScalePresentationTests.swift 验证默认和原生宽度、放大率方向、估算标记、去重后的档位门槛和按屏偏好。
- ScaleKeyPreviewTests.swift 各用独立通知中心，等待选档与松键回调。合成桌面验证方向、候选过期、松键合并、移屏、取消和重复按下。
- ModeShortcutTests.swift 验证默认和原生尺寸冲突、按屏收藏位、右键分配与替换、缺席标签、刷新率匹配、空位及手动试用往返。
- XDRTests.swift 用内存色表验证硬件识别、热状态与电源门槛、余量采样、恢复和第三方改值。
- AdvancedProtectionTests.swift 验证画面保护独立启动、旧版记录兼容、按能力跳过、单项撤下及模式试用期间的改值。
- ModeProtectionTests.swift 验证两项保护独立选择、精确像素与刷新率、按屏保存、过期确认、试用回退、设备变化和启动停用。
- ConfiguredModeTests.swift 核对按放大率取整、横竖屏的已安装尺寸和密度。未命中不回退到全部档位。
- ModeInspectionTests.swift 仅在指定参考位数时核对主屏。离线验证重复刷新率搜索、渲染位数与系统标志合并、同档冲突、跨组多选和设备身份变化。
- DisplayModeTests.swift 验证生成的横竖屏模式可双向切换。区分摄像头区域，保留密度、搜索与收藏筛选。
- MenuLayoutTests.swift 用隔离偏好和离屏窗口验证菜单折叠高度、恢复入口、图标、设备读取与关闭释放。
- ImageExportTests.swift 离屏核对首次显示的格式按钮宽度。用临时文件与合成图验证方向、透明度、原始信息移除、编码器、缩放、重名保护和中途取消。
- MediaKeyTests.swift 以合成系统事件验证亮度、音量、静音、长按、修饰键和录入避让。注入模拟授权与事件源，核对中断、取消和退订。
- MenuTests.swift 验证工具搜索的中英关键词与内外屏区分，覆盖窗口微调、进程趋势、截图裁剪、布局预览、常用颜色、文字标注、模式编号、渲染位深、同步变化量、自定边角与文本编解码。离屏验证分屏、合盖选择、断开、缩放和亮度音量控件。
- GroupDeltaTests.swift 用模拟读数验证逐项变化量、限幅、同值优先、设备更换、量程变化与读回失败隔离。
- GroupRoutingTests.swift 核对逐项名单、主屏条件、旧组兼容、成员变化、重叠组和身份冲突。
- GroupTests.swift 验证组成员、调节来源、连接条件、旧版迁移及界面尺寸匹配。

- StreamPointerTests.swift 验证裁剪、旋转、镜像、缩放、黑边和来源变化。用替身记录坐标，不移动指针。
- StreamPauseTests.swift 用合成帧验证共享来源逐路暂停、末路停采、身份复核、恢复失败和预设保留。
- StreamSetupTests.swift 以模拟权限和设备复核整屏方案重开。覆盖编号变化、重复身份、存档隔离和过期确认。
- StreamPresetTests.swift 核对预设往返、私密字段排除、窗口隔离、替换冲突、数量上限和异常存档保护。
- StreamingTests.swift 验证离页后释放来源、丢弃迟到的结果并保留输出。覆盖窗口组、裁剪映射、浮窗恢复、色表和滤镜。

- CECPowerTests.swift 用内存通道和隔离通知验证电视身份、定向电源请求、取消授权、过期与唤醒换屏。
- CECTests.swift 用合成 EDID 与内存通道验证物理和播放地址、音量键松开、输入请求、超时与热插拔拒绝。
- HardwareTests.swift 验证自动亮度、尼特读数、离线报错、控制报文与设备匹配。
- EDRSurfaceTests.swift 用合成屏幕验证亮点坐标、目标身份、休眠和镜像过滤、采样期限与峰值。
- CombinedBrightnessTests.swift 核对 15,015 个位置的单调性和往返换算。覆盖按屏存储、背光量化、延迟读回、离线中止与重复写入。

- AudioDemandTests.swift 核对菜单与窗口的独立订阅、跨输出睡眠恢复、中断和失效后的监听释放。
- AudioTests.swift 验证声音属性与音量边界。
- AudioDSPTests.swift 以合成波形核对频响、声道顺序、动态联动、跨块过渡、计量和并发换参。
- AudioSessionTests.swift 从合成流验证时钟、通道布局、输入隔离、错误缓冲和回调生命周期。
- SoftwareAudioRackTests.swift 用内存会话验证按设备保存、启动中断时释放、旧通知隔离、系统睡眠恢复和组合调节。
- AudioRoutingTests.swift 验证独立选择音量与静音、软件失效、关闭后恢复硬件和零音量策略。
- VolumeMappingTests.swift 核对组合音量两路分段曲线、最低硬件值、读数误差和正反换算。

- LayoutPresetTests.swift 验证十二种参照屏对齐、镜像和重叠限制、空身份拒绝、存档冲突、改名保留保护和载入不写屏。
- LayoutGuideTests.swift 核对网格、负坐标、缩放、重叠和参考线。用临时闭包验证识别镜像屏及关闭浮窗。
- LayoutTests.swift 验证吸附、布局保护、试用和热插拔。

- ColorPresetTests.swift 验证按屏存取、命名、坏档保留、撤销、暂停调色与曲线失败时的亮度。
- ProfileQuickTests.swift 用内存收藏、临时文件与替换快照验证五槽定位、双向循环、枚举时失效、截止边界和保留外部选择。
- DisplayChoiceTests.swift 以离屏菜单验证两类选项按屏隔离、空项隐藏、分组和七个色彩动作映射。
- ColorTests.swift 核对分通道曲线的隔离、单调性和旧输出兼容。覆盖五个收藏位、暂停调色、夜览、ICC 变换和撤回条件。

- VirtualCopyTests.swift 验证复制草稿隔离、默认仅保存、序列号与名称冲突、取消不写偏好。
- VirtualMatchTests.swift 用原生标志和合成桌面验证竖屏、已知摄像头区域、歧义屏幕排除、自定比例与可选关联。
- VirtualSpacingTests.swift 核对比例步长、范围锚点、预分配上限、横竖屏互换与旧百分比规则。
- VirtualIntentTests.swift 模拟同名配置、重复切换、试用互斥、身份变化、断开保护和失败清理。
- VirtualTests.swift 验证首选模式反馈隔离、物理尺寸、同比例范围、横竖切换、关联条件与手动接管。
- LiveVirtualTests.swift 显式启用后通过快捷指令共用的连接逻辑创建、复用和断开临时虚拟屏。核对分类、毫米尺寸、十七档比例倍数与六档放大率、搜索试用、系统声音录屏选区、自动缩放、模式保护、命令行和快捷指令切换与断开后的桌面。双屏下主屏查询与完整枚举逐字节比对。核对虚拟屏的只读位深。按标志和渲染位深验证多选交集。按列表编号往返切换并读回。组合 JSON 命令逐项核对原屏与读回。只生成采集参数，验证框选坐标、旧目标失效与旋转只读动作拒绝断开的屏幕。
- ColorIntentTests.swift 验证调色指令的重连、同名替换、坏档隔离、身份验证和越界拦截。按需读取当前屏幕的软件状态。
- ShortcutIntentTests.swift 验证苹果快捷指令的屏幕重连、模式搜索和写入验证。角度选项可往返传递。可选实机只读合盖、显示模式、旋转与 HDR。

- DisplayPatternTests.swift 在内存中绘制图案，检查采样点、手动切换、选屏条件与关闭后释放。
- DiagnosticsTests.swift 验证产品名截断、CTA 音频、色彩、两份 EDID 差异与覆盖导出。
- FineScalingTests.swift 用内存配置验证放大率步长、窄区间、重复尺寸、已安装模式与旧草稿兼容。核对命令导出与界面编码一致。
- ScalingTests.swift 使用合成面板核对缩放范围、异常输入、去重、大小端、转屏和实际可用性。
- ScalingAuditTests.swift 在内存中核验已安装配置。覆盖转屏、不同密度、无效文件、保留草稿和撤销旧确认。
- ScalingTargetTests.swift 用模拟驱动和显示模式核对实体屏资格、转向、同型号提示和过期身份。
- ScalingDraftTests.swift 验证草稿隔离、确认快照、冲突下的只读预览、授权返回顺序和移除后保留编辑内容。
- ScalingInstallationTests.swift 在临时目录内核对创建、更新、移除和冲突保护。全程不执行管理员授权。

- FeedbackTests.swift 用合成桌面验证提示目标、离线回退、三种位置、极小屏幕和分段读数。
- AdjustmentStepsTests.swift 限定总格数和两种步长。使用隔离偏好域检查默认值、越界值与单项恢复。
- ShortcutRecordingTests.swift 按物理键码验证 F1 至 F20 可单按。区分清除、取消、导航、媒体键和菜单冲突。
- VolumeKeyTests.swift 验证默认声音路径、外屏唯一性、惰性选屏、按键顺序、屏幕重连和失败清理。
- MonitorIntentTests.swift 验证六个外屏动作的身份、量程、拒绝越界、静音、读回和写入授权。实机只读验证内屏不会入选。
- MonitorAudioTests.swift 验证外屏音量限幅、量程、静音、换屏中止和读回不一致，全部使用内存通道。
- ShortcutTests.swift 验证四种亮度目标、焦点读取时机、指针屏模式、显示器睡眠、内建屏优先、混合步长连按、组合亮度与旧按键存档。

- LidPolicyTests.swift 验证仅内屏时按需停读、两次确认和独立睡眠选项。模拟唤醒、外屏插拔、开盖恢复、恢复/唤醒失败后重检重试、单屏开盖兜底点亮及重启接管持久化断屏。
- AdvancedTests.swift 核对铰链与电源标志冲突、摄像头模式、设备分类、虚拟屏厂商与已连接项强判定、系统清单漏报时的直连重连兜底和断屏记录持久化。分别启用外屏合盖、独立内屏保持唤醒与睡眠的只读实测。

- NetworkTests.swift 验证私网地址和协议请求。

- DisplaySelectionTests.swift 用内屏多语言词典和合成 EDID 区分产品名与桌面名称。验证选屏交集、镜像标志、负坐标与只读约束。
- SignalTrialTests.swift 使用合成链路验证格式交集、双读、超时还原、冲突停止和 XDR 互斥。
- DisplayAdjustmentTests.swift 用内存读写验证 HDR 与旋转语法、方向环绕、取消、目标变化与恢复复查。
- JSONCommandTests.swift 验证只读位深与缺测、模式编号读写、编号漂移保护、主屏读取范围与身份、请求去重、按序读取、逐项状态和错误、组合写入与换屏保护。
- CommandTests.swift 验证主屏直读、列表单次读取、完整枚举结果一致、已安装缩放状态与离线 XML、模式组合与回退、合盖与睡眠、选屏、色彩、余量只读、主屏快照与 MCP 边界。
- DisplayActionTests.swift 用合成读数验证完整模式、可变刷新率、背光量化误差和读写期间换屏。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
