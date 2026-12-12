# Diagnostics/
> L2 | 父级: [OpenBetterDisplay](../CLAUDE.md)

EDIDReadings.swift: 通过 AdvancedDisplayAPI 读取系统记录。通过 Hardware 读取显示通道。核对设备身份后才交付两个结果与字节差异。
EDIDRecord.swift: 校验基本块及扩展块。解析接口、位深、十位色度坐标和详细时序。界面与命令行共用报告。
CTAExtension.swift: 按声明边界解码 CTA 音频、色彩、HDR 和 HDMI 厂商块。保留扩展时序，拒绝截断的数据。
DisplayOverride.swift: 核对设备型号，生成大端的标准分辨率、旧版兼容或高分辨率请求。保留旧版诊断导出格式。
ScalingPlan.swift: 按原生宽高比裁剪缩放区间，合并自定义尺寸并去重。用系统模式独立判断当前可用性。
DiagnosticsPanel.swift: 分开显示系统记录、显示通道和导入文件。仅按选定来源导出，不改系统配置。

显示通道由 IOAV 或 IOKit 提供，读取结果受驱动缓存影响。
[苹果的模式解析](https://github.com/apple-oss-distributions/IOKitUser/blob/IOKitUser-1445.71.1/graphics.subproj/IOGraphicsLib.c#L3790-L3801)区分安装选项和[模式标志](https://github.com/apple-oss-distributions/IOGraphics/blob/main/IOGraphicsFamily/IOKit/graphics/IOGraphicsTypes.h#L176-L178)。模式请求不能证明系统已接受。
[EDID 色度和接口](https://en.wikipedia.org/wiki/Extended_Display_Identification_Data) 代表设备声明，不表示当前输出。
[CTA 亮度换算](https://code.googlesource.com/linux/torvalds/linux/+/10dd1a736d557e310a77117832874729a0175d57/drivers/gpu/drm/drm_edid.c) 描述内容目标，不能替代面板测量。
[CTA 音频和色彩](https://emersion.pages.freedesktop.org/libdisplay-info/libdisplay-info/cta.h.html) 按短音频描述符和扩展标签解析。

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
