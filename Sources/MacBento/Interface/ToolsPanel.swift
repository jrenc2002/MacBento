/**
 * [INPUT]: Workspace 提供活动桌面和缺席的内建屏。工具索引补充固定入口与中英文搜索词。
 * [OUTPUT]: ToolGroup 为侧栏和首页提供同一组目的地。ToolsPanel 按名称或用途查找并打开工具。
 * [POS]: 首页只读已有快照。选择入口才创建详情页，搜索不会访问硬件或请求权限。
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
                      "window tile snap halves thirds 分屏 左右 上下 四角 三等分 居中"),
            ToolEntry(.launcher, "快速启动", "找应用、收藏和打开", "square.grid.3x3", .indigo,
                      "应用 启动器 收藏 Finder launcher apps search pinyin 拼音 首字母"),
            ToolEntry(.battery, "电池状态", "电量、估时与循环次数", "battery.75percent", .green,
                      "power battery 电源 健康 充电 低电量 热状态 监控"),
            ToolEntry(.capture, "截屏与录屏", "主屏、窗口和选区", "camera.viewfinder", .orange,
                      "capture screenshot recording 截图 录制 录像 倒计时 剪贴板"),
            ToolEntry(.textScan, "图片转文字", "识别中英文", "text.viewfinder", .teal,
                      "OCR 图片识别 截图 文字 中英文 剪贴板 text recognition"),
            ToolEntry(.pixel, "屏幕取色", "采集与转换色值", "eyedropper", .pink,
                      "HEX RGB HSL 颜色 转换 color picker 吸管")
        ]),
        ToolGroup(id: "工作区", entries: [
            ToolEntry(.layout, "排列与镜像", "调整位置、主屏和镜像", "rectangle.3.group", .indigo,
                      "arrange layout mirror 主显示器 布局"),
            ToolEntry(.groups, "显示器组", "同步多块屏幕的设置", "rectangle.connected.to.line.below", .teal,
                      "group sync 亮度 背光 分组"),
            ToolEntry(.virtual, "虚拟显示器", "创建和连接虚拟屏幕", "plus.rectangle.on.rectangle", .purple,
                      "virtual display hidpi 分辨率"),
            ToolEntry(.stream, "画中画与串流", "浮窗、裁剪和视频滤镜", "pip", .pink,
                      "pip stream 窗口 画面")
        ]),
        ToolGroup(id: "控制", entries: [
            ToolEntry(.audio, "声音", "输出设备、音量和均衡器", "speaker.wave.2.fill", .orange,
                      "audio volume sound 静音 balance 平衡 调音 音效 声道 滤波 动态 压缩器 噪声门 电平 eq equalizer"),
            ToolEntry(.network, "局域网设备", "连接电视和接收机", "network", .green,
                      "network remote tv 电视 遥控"),
            ToolEntry(.shortcuts, "快捷键与启动", "自定义按键和登录启动", "command", .blue,
                      "hotkey shortcuts startup launch 开机 菜单栏")
        ])
    ]

    static func catalog(screens: [DisplayInfo], panel: BuiltInRecovery?) -> [ToolGroup] {
        let lid = "内建屏 合盖 铰链 屏盖 开盖 lid hinge"
        var displays = screens.map { screen in
            ToolEntry(.screen(screen.id), screen.name, screen.current.title + " · " + screen.current.rate,
                      screen.symbol, .blue, "显示器 亮度 灵活缩放 色彩 刷新率 分辨率 诊断 display brightness hdr edid icc hidpi scaling "
                      + (screen.builtIn ? lid : "外接屏"))
        }
        if let panel {
            displays.append(ToolEntry(.screen(panel.target.id), panel.target.name, panel.state.rawValue,
                                      "laptopcomputer", .cyan, lid + " 重新连接 恢复 reconnect"))
        }
        return displays.isEmpty ? utilities : [ToolGroup(id: "显示器", entries: displays)] + utilities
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
    @State private var search = ""
    let catalog: [ToolGroup]

    var body: some View {
        let groups = catalog.compactMap { $0.matching(search) }
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 64, height: 64).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("MacBento").font(.largeTitle.weight(.bold))
                        Text("Mac 常用工具").foregroundStyle(.secondary)
                    }
                    Spacer()
                    TextField("搜索工具或功能", text: $search)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 215)
                        .onSubmit {
                            if groups.count == 1, groups[0].entries.count == 1 {
                                workspace.page = groups[0].entries[0].id
                            }
                        }
                        .onExitCommand { search = "" }
                }
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 9) {
                        Text(group.id).font(.headline)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 10) {
                            ForEach(group.entries) { entry in
                                Button { workspace.page = entry.id } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: entry.symbol)
                                            .font(.system(size: 17, weight: .medium))
                                            .foregroundStyle(.white).frame(width: 36, height: 36)
                                            .background(entry.tint.gradient, in: RoundedRectangle(cornerRadius: 9))
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(entry.title).fontWeight(.medium)
                                            Text(entry.subtitle).font(.callout).foregroundStyle(.secondary)
                                        }.lineLimit(1)
                                        Spacer(minLength: 0)
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                                    }
                                    .padding(13)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(ToolButtonStyle())
                            }
                        }
                    }
                }
                if groups.isEmpty {
                    ContentUnavailableView.search(text: search)
                    Button("显示所有工具") { search = "" }.frame(maxWidth: .infinity)
                }
            }
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct ToolButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor),
                        in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.primary.opacity(0.075)))
    }
}
