# Diagnostics/
> L2 | 父级: [MacBento](../CLAUDE.md)

EDIDReadings.swift: 通过 AdvancedDisplayAPI 读取系统记录。通过 Hardware 读取显示通道。核对设备身份后才交付两个结果与字节差异。
EDIDRecord.swift: 校验基本块及扩展块。拒绝将异常编码的产品名截为短名。解析接口、位深、十位色度坐标和详细时序。汇总各块 HDMI 物理地址，交由 CEC 核对唯一性。
CTAExtension.swift: 按声明边界解码 CTA 音频、色彩、HDR 和 HDMI 厂商块。保留扩展时序和各 HDMI 物理地址，拒绝截断的数据。
DisplayOverride.swift: 用数值型号确定安装路径，生成大端的标准分辨率、旧版兼容或高分辨率请求。保留旧版诊断导出格式。
ScalingPlan.swift: 按宽度或放大率生成等比例尺寸。跳过取整重复区间，合并自定项并标出重复。按转向还原桌面尺寸，严格区分 1× 和 2× 渲染像素。
ScalingTarget.swift: 比对桌面身份、驱动链和原生标志。模式浏览器可只复核直连型号与身份。排除虚拟屏与镜像。从同一次枚举提取面板尺寸和核验所需的模式。
ScalingDraft.swift: 按型号分开保存草稿与上次应用记录。仅当记录能还原磁盘文件时才用于撤销编辑。
ScalingAudit.swift: 复核已安装文件的摘要和型号，逐项比对编码和系统模式。未请求的密度不计缺失，保留未知条目的原始位置。按转向和精确密度向浏览器交付可用模式。
ScalingAuditSheet.swift: 筛选已安装尺寸中可用的 HiDPI、标准或缺失模式。未识别条目单列。
ScalingEditor.swift: 刷新保留草稿，文件改变后撤销旧确认。未知内容仅供查看。授权成功并核对磁盘后登记方案。
ScalingPanel.swift: 显示已安装配置的核验摘要和独立草稿。预览并列放大率、渲染像素与可用模式。手动刷新或应用回到前台时重读系统模式与文件。
ScalingInstallation.swift: 以 XML 注释和摘要识别本工具写入的文件。授权后再次比对旧内容，按型号安装、替换或移除。系统文件与实际可用模式分开核对。
DisplayPattern.swift: Core Graphics 直接绘制网格、纯色、中灰、十六级灰阶和渐变。小样与检测窗共用路径。长按方向键不重复切图。
DisplayPatternSession.swift: 点击后复用 ModeRecovery 核对选中屏幕与独立桌面。只在全屏窗口存在时订阅屏幕与空间通知。失焦、休眠或显示变化时释放窗口。
DisplayPatternControls.swift: 诊断页展示九种小样和目测要点。点按小样只更新本页，点击全屏按钮才请求检测。
DiagnosticsPanel.swift: 工作区选屏供检测图复核。分开显示系统记录、显示通道和导入文件。仅按选定来源导出，不改系统配置。

[EIZO 检测示例](https://www.eizo.eu/monitor-test/)列出纯色、亮度均匀性和渐变的目测要点。图案由应用即时绘制，不能替代硬件校准。

显示通道由 IOAV 或 IOKit 提供，读取结果受驱动缓存影响。
[同型号配置](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/system-configuration/)影响相同厂商和产品编号。安装路径参照[外接屏覆盖配置](https://github.com/kirakirag/hidpi)。[系统授权](https://developer.apple.com/library/archive/documentation/AppleScript/Conceptual/AppleScriptLangGuide/reference/ASLR_cmds.html)只用于界面确认的系统配置写入。
[苹果的模式解析](https://github.com/apple-oss-distributions/IOKitUser/blob/IOKitUser-1445.71.1/graphics.subproj/IOGraphicsLib.c#L3790-L3801)区分安装选项和[模式标志](https://github.com/apple-oss-distributions/IOGraphics/blob/main/IOGraphicsFamily/IOKit/graphics/IOGraphicsTypes.h#L176-L178)。模式请求不能证明系统已接受。
[EDID 色度和接口](https://en.wikipedia.org/wiki/Extended_Display_Identification_Data) 代表设备声明，不表示当前输出。
[CTA 亮度换算](https://code.googlesource.com/linux/torvalds/linux/+/10dd1a736d557e310a77117832874729a0175d57/drivers/gpu/drm/drm_edid.c) 描述内容目标，不能替代面板测量。
[CTA 音频和色彩](https://emersion.pages.freedesktop.org/libdisplay-info/libdisplay-info/cta.h.html) 按短音频描述符和扩展标签解析。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
