# Shortcuts/
> L2 | 父级: [MacBento](../CLAUDE.md)

- AdjustmentSteps.swift 按总格数换算标准与微调幅度。提供折叠编辑区，保留独立偏好和默认值。
- VolumeKeys.swift 为声音快捷键独立选择默认输出、同名外屏、指针、焦点或主屏。外屏连按只合并相邻的音量步长，保留静音顺序。失败时停止本屏队列。
- BacklightKeys.swift 对手动亮度键按指针、焦点、主屏或全部屏幕选屏。保留内建屏专用键。仅合并同屏、同量程的连续按键。组合亮度须先启用并核实当前位置。
- ModeSlots.swift 逐屏存储星标与五个[模式编号](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/display-mode/)。表格分配时自动收藏。替换编号保留星标，取消星标时清空对应位置。失效编号只解析标签，禁止试用。
- ScaleKeyPreview.swift 锁定起始屏幕、单位和筛选后的档位。长按只步进提示，松键后合并选择。桌面变化、睡眠或用户切换时释放计时和订阅。
- ScreenShortcut.swift 与模式浏览器共用系统标志，选择默认、原生或半尺寸模式。按指针屏的完整模式匹配编号收藏和上次保留项。可按列表顺序循环收藏。仅缩放步进使用滑块范围。切换 HiDPI 保持桌面尺寸，调刷新率保持渲染尺寸。睡眠针对所有显示器。
- DisplayEntities.swift 按 UUID 和完整模式构造快捷指令选项。重连后按当前桌面复核。排除身份重复的屏幕。
- VirtualIntents.swift 搜索已存虚拟屏，按配置编号重新定位。读取连接或在系统验证身份后切换。
- MonitorIntents.swift 只列出已唤醒的独立外屏。按 UUID 重新选屏，读取或设置音量、静音和对比度。绝对百分比按设备量程取整。
- AdvancedIntents.swift HDR 和旋转读取动作复查当前桌面。写入要求系统验证身份并复用 DisplayTrial。角度可直接传回设置动作。
- DisplayIntents.swift 硬件亮度和显示模式动作核对单屏身份及写入结果。夜览和原彩显示复用系统色彩命令。写入要求系统验证身份。
- ColorIntents.swift 按 UUID 和预设名称重新取值。单屏调整软件亮度、调色开关和色彩预设。不自动开启已暂停的调色。
- DeviceIntents.swift 按次读取电量、铰链角度或合盖状态。不启动定时任务和睡眠操作。
- ShortcutKey.swift 按物理键码放行单按的 F1 至 F20，分开判定录入命令、媒体键和全局组合。比对系统保留项和菜单字符。微调复用原动作的方向和目标。双窗分屏按布局名称独立绑定。纯文本和图片转换键只发出打开请求。防休眠键与立即睡眠分开绑定。分辨率和色彩各有五个独立收藏位及循环按键。
- ShortcutController.swift 启动判断兼容旧版空集合。主线程注册全局快捷键，拒绝重复绑定。只向连续选档动作派发松键。仅在录入时监听本地按键。Esc 取消，删除键清除，Tab 返回系统导航。清空最后一项时移除绑定偏好。
- FeedbackOptions.swift 独立选择提示屏幕、位置、进度条样式和百分比。受调节屏幕缺失时，退回指针屏。
- ShortcutFeedback.swift 在所选屏幕的可见区域显示玻璃浮窗。连按时复用，隐藏时释放视图与任务。
- MediaKeySequence.swift 识别五个顶排媒体键。保存亮度通道和声音选择。同一次长按沿用首次动作，静音不连发。
- MediaKeys.swift 授权后仅订阅系统定义事件。所选按键交给工作区，其余原样转发。中断和关闭时释放事件源并作废待执行动作。
- MediaKeySection.swift 在快捷键页选择亮度通道和声音接管。显示授权、接收与中断状态。只有点按请求授权才出现系统授权提示。
- ShortcutsPanel.swift 嵌入顶排按键、菜单栏图标与布局。核对打包动作后提供苹果快捷指令入口、外屏硬件、虚拟屏连接条件和即时设置说明。说明选档时机，分别选择声音和亮度目标，设置共用步长，标出全局按键冲突。通过 SMAppService 配置登录启动。

[亮度和音量快捷键目标](https://betterdisplay.pro/guide/interface-reference/settings/keyboard/target-displays/)不影响显示模式键。默认沿用鼠标指针。
[自定义快捷键](https://betterdisplay.pro/guide/interface-reference/settings/keyboard/shortcuts/)的录入规则适用于键盘事件。同一组合只绑定一个动作。
[顶排媒体键](https://betterdisplay.pro/guide/interface-reference/settings/keyboard/native-keyboard-control/)单独选择。使用[会话事件源](https://developer.apple.com/documentation/coregraphics/cgevent/tapcreate%28tap%3Aplace%3Aoptions%3Aeventsofinterest%3Acallback%3Auserinfo%3A%29)筛选系统控制键。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
