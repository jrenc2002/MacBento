# Diagnostics/
> L2 | 父级: [MacBento](../CLAUDE.md)

EDIDReadings.swift: 通过 AdvancedDisplayAPI 读取系统记录。通过 Hardware 读取显示通道。核对设备身份后才交付两个结果与字节差异。
EDIDRecord.swift: 校验基本块及扩展块。解析接口、位深、十位色度坐标和详细时序。界面与命令行共用报告。
CTAExtension.swift: 按声明边界解码 CTA 音频、色彩、HDR 和 HDMI 厂商块。保留扩展时序，拒绝截断的数据。
DisplayOverride.swift: 用数值型号确定安装路径，生成大端的标准分辨率、旧版兼容或高分辨率请求。保留旧版诊断导出格式。
ScalingPlan.swift: 按原生宽高比裁剪缩放区间，合并自定义尺寸并去重。用系统模式独立判断当前可用性。
ScalingTarget.swift: 比对桌面身份、驱动链和原生模式标志。排除虚拟屏与镜像，区分未旋转的面板尺寸和显示尺寸。
ScalingDraft.swift: 按型号分开保存草稿与上次应用记录。仅当记录能还原磁盘文件时才用于撤销编辑。
ScalingEditor.swift: 缓存草稿对应的预览。仅在已安装时逐次比对文件。确认时冻结内容，写入前重新定位设备，成功后登记方案。
ScalingPanel.swift: 显示面板尺寸、配置和冲突。按桌面尺寸对照渲染尺寸与系统模式，分开导出和授权入口。
ScalingInstallation.swift: 以 XML 注释和摘要识别本工具写入的文件。授权后再次比对旧内容，按型号安装、替换或移除。系统文件与实际可用模式分开核对。
DiagnosticsPanel.swift: 分开显示系统记录、显示通道和导入文件。仅按选定来源导出，不改系统配置。

显示通道由 IOAV 或 IOKit 提供，读取结果受驱动缓存影响。
[同型号配置](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/system-configuration/)影响相同厂商和产品编号。安装路径参照[外接屏覆盖配置](https://github.com/kirakirag/hidpi)。[系统授权](https://developer.apple.com/library/archive/documentation/AppleScript/Conceptual/AppleScriptLangGuide/reference/ASLR_cmds.html)只用于界面确认的系统配置写入。
[苹果的模式解析](https://github.com/apple-oss-distributions/IOKitUser/blob/IOKitUser-1445.71.1/graphics.subproj/IOGraphicsLib.c#L3790-L3801)区分安装选项和[模式标志](https://github.com/apple-oss-distributions/IOGraphics/blob/main/IOGraphicsFamily/IOKit/graphics/IOGraphicsTypes.h#L176-L178)。模式请求不能证明系统已接受。
[EDID 色度和接口](https://en.wikipedia.org/wiki/Extended_Display_Identification_Data) 代表设备声明，不表示当前输出。
[CTA 亮度换算](https://code.googlesource.com/linux/torvalds/linux/+/10dd1a736d557e310a77117832874729a0175d57/drivers/gpu/drm/drm_edid.c) 描述内容目标，不能替代面板测量。
[CTA 音频和色彩](https://emersion.pages.freedesktop.org/libdisplay-info/libdisplay-info/cta.h.html) 按短音频描述符和扩展标签解析。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
