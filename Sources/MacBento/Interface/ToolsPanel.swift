/**
 * [INPUT]: Workspace 提供活动桌面和缺席的内建屏。QuickCalculation 识别算式、单位换算和时间戳，其他输入用于筛选工具。
 * [OUTPUT]: ToolGroup 为侧栏与首页提供统一入口。中英文关键词把工具动作指向所属页面，分辨率收藏与渲染位深指向在线屏幕。ToolsPanel 展示搜索结果或计算卡片。
 * [POS]: 首页只读已有快照。窗口微调、裁剪与进程趋势共用已有工具入口。HDMI 遥控搜索只列外接屏。选择入口才创建详情页，搜索不会访问硬件或请求权限。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct ToolEntry: Identifiable {
    let id: Page
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    let terms: String

    init(_ page: Page, _ title: String, _ subtitle: String, _ symbol: String, _ tint: Color, _ terms: String) {
        self.id = page
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.tint = tint
        self.terms = terms
    }
}

struct ToolGroup: Identifiable {
    let id: String
    let entries: [ToolEntry]

    static let utilities = [
        ToolGroup(id: "常用工具", entries: [
            ToolEntry(.tiling, "快速分屏", "平铺、跨屏和还原窗口", "rectangle.split.2x1", .blue,
                      "window tile nudge resize align edge 窗口微调 微移 窗口贴边 缩放窗口 snap areas halves thirds grid pair swap drag to tile 拖动分屏 拖动预设 自定边角 拖边 边角 平铺预览 双窗 双窗口 双窗分屏 交换 并排 网格 框选 分屏 左右 上下 四角 三等分 居中"),
            ToolEntry(.launcher, "快速启动", "找应用、计算与换算", "square.grid.3x3", .indigo,
                      "应用 启动器 收藏 Finder launcher apps search pinyin 拼音 首字母 计算器 算式 calculator 单位换算 英寸 厘米 像素等分 unit conversion 时间换算 时间戳 timestamp unix"),
            ToolEntry(.capture, "截屏与录屏", "截屏、录屏和图片置顶", "camera.viewfinder", .orange,
                      "capture screenshot crop 截屏裁剪 截图裁剪 裁切 markup annotation text labels step numbers 文字标注 自动序号 箭头 方框 实心遮盖 截图标注 标注图片 recording system audio microphone 系统声音 系统音频 麦克风 full display 指定屏幕 整屏目标 截图 录制 录像 录屏画质 帧率上限 画面上限 720p 1080p 1440p 2160p fps recording quality 倒计时 剪贴板 图片置顶 浮窗 pin"),
            ToolEntry(.imageExport, "图片转换", "批量压缩、缩小与转格式", "photo.stack", .purple,
                      "批量转换 图片压缩 照片 格式 缩放 尺寸 隐私 定位 EXIF PNG JPEG JPG HEIC TIFF resize convert image export"),
            ToolEntry(.textScan, "图片转文字", "框选或导入中英文图片", "text.viewfinder", .teal,
                      "OCR 图片识别 屏幕识别 框选屏幕 screen region 截图 文字 中英文 剪贴板 text recognition"),
            ToolEntry(.plainText, "纯文本工具", "去重、JSON 与编解码", "textformat", .cyan,
                      "剪贴板 清除格式 去空格 去重 空行 断行 大小写 字数 行数 格式转换 plain text clipboard JSON 格式化 压缩 校验 URL Base64 编码 解码 format minify validate encode decode"),
            ToolEntry(.pixel, "屏幕取色", "屏幕、图片与主色", "eyedropper", .pink,
                      "HEX RGB HSL CSS SwiftUI AppKit unit rgb swatches saved colors 常用颜色 命名色 颜色 转换 color picker 吸管 图片取色 色板 主色 像素 palette magnifier"),
            ToolEntry(.qrCode, "二维码", "生成、框选与识别", "qrcode", .indigo,
                      "二维码 扫码 识别 屏幕识别 框选屏幕 screen region 生成 图片 链接 网址 剪贴板 qr code png")
        ]),
        ToolGroup(id: "工作区", entries: [
            ToolEntry(.layout, "排列与镜像", "调整位置、主屏和镜像", "rectangle.3.group", .indigo,
                      "arrange layout mirror align displays layout preview 主显示器 布局 参照屏对齐 布局预览 重命名布局"),
            ToolEntry(.groups, "显示器组", "同步多块屏幕的设置", "rectangle.connected.to.line.below", .teal,
                      "group sync receivers sources delta 同步变化量 亮度差 亮度 背光 分组 分项同步 独立来源 同步来源 接收屏幕"),
            ToolEntry(.virtual, "虚拟显示器", "创建和连接虚拟屏幕", "plus.rectangle.on.rectangle", .purple,
                      "virtual display duplicate 虚拟屏复制 复制为新配置 aspect ratio 自定宽高比 比例倍数 匹配实体屏 hidpi 分辨率"),
            ToolEntry(.stream, "画中画与串流", "浮窗、裁剪和视频滤镜", "pip", .pink,
                      "pip setup 画中画方案 重开原屏 stream pointer cursor 指针定位 原屏指针 pause resume 暂停 继续串流 冻结 窗口 画面")
        ]),
        ToolGroup(id: "控制", entries: [
            ToolEntry(.battery, "电池状态", "电量、估时与防休眠", "battery.75percent", .green,
                      "power battery trend 电池趋势 电池功率 充放电 功率曲线 电源 健康 充电 低电量 充电提醒 电量提醒 电量通知 充满 阈值 battery alert 热状态 监控 循环次数 保持唤醒 防止睡眠 阻止睡眠 防休眠请求 保持亮屏 sleep assertions 常亮 清醒 awake caffeine amphetamine"),
            ToolEntry(.activity, "活动监控", "进程、磁盘读写和网速", "waveform.path.ecg", .mint,
                      "活动监视器 监控器 进程详情 进程趋势 峰值 process trends peak 父子进程 进程跳转 父进程 子进程 parent child 线程 uptime threads process details 系统性能 CPU 内存 进程 磁盘 读写 读出 写入 disk io 交换空间 网络 上传 下载 activity monitor stats memory"),
            ToolEntry(.audio, "声音", "音量和均衡器", "speaker.wave.2.fill", .orange,
                      "audio volume sound 输出设备 静音 balance 平衡 调音 音效 声道 滤波 动态 压缩器 噪声门 电平 eq equalizer"),
            ToolEntry(.network, "局域网设备", "连接电视和接收机", "network", .green,
                      "network remote tv 电视 遥控"),
            ToolEntry(.shortcuts, "快捷键与启动", "菜单栏、按键和登录项", "command", .blue,
                      "hotkey shortcuts media keys 键盘 顶排 媒体键 亮度键 静音键 音量键 外屏扬声器 DDC/CI 音量与静音 调节目标 volume keys startup launch 开机 菜单栏 图标 菜单布局 自定 隐藏 菜单图标 menu icon layout 苹果 快捷指令 自动化 外屏静音 对比度 monitor contrast mute 虚拟屏连接 切换虚拟屏 virtual connection hdr 旋转 角度 rotation")
        ])
    ]

    static func catalog(screens: [DisplayInfo], panel: BuiltInRecovery?) -> [ToolGroup] {
        let lid = "内建屏 合盖 铰链 屏盖 开盖 lid hinge"
        var displays = screens.map { screen in
            ToolEntry(.screen(screen.id), screen.name, screen.current.title + " · " + screen.current.rate,
                      screen.symbol, .blue, "显示器 亮度 画面保护 模式保护 configuration protection 灵活缩放 放大率 已配置 档位 magnification 色彩预设 调光 color presets 刷新率 分辨率 模式筛选 分辨率收藏 系统模式 mode slots 渲染位深 bit depth mode filters 诊断 坏点 灰阶 屏幕检测 屏幕测试 检测图 dead pixel monitor test display brightness hdr 旋转 角度 rotation edid icc hidpi scaling "
                      + (screen.builtIn ? lid + " XDR" : "外接屏 传输色彩 信号格式 色彩格式 signal format RGB YCbCr HDMI-CEC 电视遥控 电视电源 唤醒电视 电视待机 电源联动 tv power 输入源"))
        }
        if let panel {
            displays.append(ToolEntry(.screen(panel.target.id), panel.target.name, panel.state.rawValue,
                                      "laptopcomputer", .cyan, lid + " 重新连接 恢复 reconnect"))
        }
        var result = utilities
        if !displays.isEmpty { result.insert(ToolGroup(id: "显示器", entries: displays), at: 1) }
        return result
    }

    func matching(_ search: String) -> ToolGroup? {
        let words = search.split(whereSeparator: \.isWhitespace)
        if words.isEmpty { return self }
        let filtered = entries.filter { entry in
            let text = [id, entry.title, entry.subtitle, entry.terms].joined(separator: " ")
            return words.allSatisfy { text.localizedCaseInsensitiveContains(String($0)) }
        }
        return filtered.isEmpty ? nil : ToolGroup(id: id, entries: filtered)
    }
}

struct ToolsPanel: View {
    @EnvironmentObject private var workspace: Workspace
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @State private var search = ""
    @State private var copied = false
    @FocusState private var searching: Bool
    let catalog: [ToolGroup]

    var body: some View {
        let calculation = QuickCalculation.result(for: search)
        let groups = calculation == nil ? catalog.compactMap { $0.matching(search) } : []
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 50, height: 50).accessibilityHidden(true)
                    Text("MacBento").font(.system(size: 26, weight: .bold, design: .rounded))
                    Spacer(minLength: 12)
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("搜索工具、算式、换算或时间戳", text: $search)
                            .textFieldStyle(.plain)
                            .focused($searching)
                            .onSubmit {
                                if let calculation {
                                    copied = CalculationCard.copy(calculation)
                                } else if groups.count == 1, groups[0].entries.count == 1 {
                                    workspace.page = groups[0].entries[0].id
                                }
                            }
                            .onExitCommand { search = ""; searching = false }
                        if !search.isEmpty {
                            Button("清空", systemImage: "xmark.circle.fill") { search = ""; searching = true }
                                .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 14).frame(maxWidth: 250, minHeight: 36)
                    .toolSurface(radius: 20)
                    .contentShape(Capsule()).onTapGesture { searching = true }
                }
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 9) {
                        Text(group.id).font(.headline)
                        let featured = group.id == ToolGroup.utilities.first?.id
                        let columns = group.entries.count == 3 || featured ? CGFloat(185) : 222
                        let size: GridItem.Size = group.entries.count == 1 ? .flexible() : .adaptive(minimum: columns)
                        LazyVGrid(columns: [GridItem(size, spacing: 10)], spacing: 9) {
                            ForEach(group.entries) { entry in
                                Button { workspace.page = entry.id } label: {
                                    HStack(spacing: 11) {
                                        Image(systemName: entry.symbol)
                                            .font(.system(size: featured ? 19 : 16, weight: .medium))
                                            .foregroundStyle(.white)
                                            .frame(width: featured ? 38 : 32, height: featured ? 38 : 32)
                                            .background(entry.tint.gradient, in: RoundedRectangle(cornerRadius: featured ? 11 : 9))
                                            .accessibilityHidden(true)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(entry.title).fontWeight(.semibold)
                                            Text(entry.subtitle).font(.callout).foregroundStyle(.secondary)
                                        }.lineLimit(1)
                                        Spacer(minLength: 0)
                                        if !featured {
                                            Image(systemName: "chevron.right").font(.caption.weight(.medium))
                                                .foregroundStyle(.tertiary).accessibilityHidden(true)
                                        }
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, featured ? 13 : 9)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(ToolButtonStyle(featured: featured))
                                .help(entry.subtitle)
                            }
                        }
                        .groupToolGlass(featured)
                    }
                }
                if let calculation {
                    CalculationCard(result: calculation, copied: $copied)
                } else if groups.isEmpty {
                    ContentUnavailableView.search(text: search)
                    Button("显示所有工具") { search = "" }.frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 22).padding(.vertical, 16)
            .onChange(of: search) { copied = false }
        }
        .background {
            Color(nsColor: .windowBackgroundColor)
            if !opaque {
                LinearGradient(colors: [.cyan.opacity(0.13), .indigo.opacity(0.07), .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }
}

private struct ToolButtonStyle: ButtonStyle {
    let featured: Bool
    @State private var hovering = false

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        let radius: CGFloat = featured ? 19 : 14
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let label = configuration.label
            .background((configuration.isPressed ? Color.accentColor.opacity(0.17) :
                         hovering ? Color.primary.opacity(0.055) : .clear), in: shape)
            .onHover { hovering = $0 }
        if featured {
            label.toolSurface(radius: radius)
        } else {
            label.background(.background.opacity(0.73), in: shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.065)))
        }
    }
}

// MARK: - 分组渲染原生玻璃控件，减少透明度时改用不透明的系统底色。
extension View {
    @ViewBuilder func groupToolGlass(_ enabled: Bool = true) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *), enabled {
            GlassEffectContainer(spacing: 6) { self }
        } else { self }
        #else
        self
        #endif
    }

    func toolSurface(radius: CGFloat) -> some View {
        modifier(ToolSurface(radius: radius))
    }
}

private struct ToolSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    let radius: CGFloat

    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if opaque {
            content.background(Color(nsColor: .controlBackgroundColor), in: shape)
                .overlay(shape.strokeBorder(.secondary.opacity(0.3)))
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26, *) {
                // 玻璃只作用于背景，标题和图标始终沿用当前窗口的前景色。
                content.background {
                    Color.clear.glassEffect(.regular.interactive(), in: shape)
                        .background(.background.opacity(0.36), in: shape)
                        .overlay(shape.strokeBorder(.primary.opacity(0.075)))
                }
            } else {
                content.background(.regularMaterial, in: shape)
            }
            #else
            content.background(.regularMaterial, in: shape)
            #endif
        }
    }
}
