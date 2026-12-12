/**
 * [INPUT]: Workspace 提供屏幕与选择，ToolGroup 给侧栏和工具首页提供同一份目录。
 * [OUTPUT]: ControlWindow 按选择挂载工具和显示器页面。图片转换和纯文本编辑各自独占任务，切页释放。
 * [POS]: 详情视图随设备身份重建，防止在切屏时沿用上一台设备的滑块状态。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct ControlWindow: View {
    @EnvironmentObject var workspace: Workspace

    var body: some View {
        let catalog = ToolGroup.catalog(screens: workspace.screens, panel: workspace.missingPanel)
        NavigationSplitView {
            List(selection: $workspace.page) {
                Label("所有工具", systemImage: "square.grid.2x2").tag(Page.tools)
                ForEach(catalog) { group in
                    Section(group.id) {
                        ForEach(group.entries) { entry in
                            Label {
                                if case .screen = entry.id {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(entry.title).lineLimit(1)
                                        Text(entry.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }.padding(.vertical, 4)
                                } else {
                                    Text(entry.title)
                                }
                            } icon: { Image(systemName: entry.symbol) }
                            .tag(entry.id)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 184, ideal: 215, max: 310)
        } detail: {
            detail(catalog)
                .frame(minWidth: 540, maxWidth: .infinity, minHeight: 545, maxHeight: .infinity)
                .safeAreaInset(edge: .bottom) { TrialBanner(trial: workspace.trial) }
                .toolbar {
                    Button("刷新", systemImage: "arrow.clockwise") { workspace.refresh() }
                        .help("重新读取显示器")
                    Button("显示器设置", systemImage: "gearshape") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }.help("打开系统显示器设置")
                }
        }
    }

    @ViewBuilder private func detail(_ catalog: [ToolGroup]) -> some View {
        switch workspace.page {
        case .tools: ToolsPanel(catalog: catalog).navigationTitle("所有工具")
        case .tiling: TilingPanel().navigationTitle("快速分屏")
        case .launcher: LauncherPanel().navigationTitle("快速启动")
        case .pixel: PixelPanel().navigationTitle("屏幕取色")
        case .battery: BatteryPanel().navigationTitle("电池状态")
        case .activity: ActivityPanel().navigationTitle("活动监控")
        case .capture: CapturePanel().navigationTitle("截屏与录屏")
        case .imageExport: ImageExportPanel().navigationTitle("图片转换")
        case .textScan: TextScanPanel().navigationTitle("图片转文字")
        case .plainText: PlainTextPanel().navigationTitle("纯文本工具")
        case .qrCode: QRCodePanel().navigationTitle("二维码")
        case .screen(let id):
            if let screen = workspace.screens.first(where: { $0.id == id }) {
                DisplayDetail(screen: screen).id(screen.uuid).navigationTitle(screen.name)
            } else if let panel = workspace.missingPanel, panel.target.id == id {
                BuiltInPanel(panel: panel).navigationTitle(panel.target.name)
            }
        case .layout: LayoutPanel().navigationTitle("排列与镜像")
        case .groups: GroupsPanel().navigationTitle("显示器组")
        case .virtual: VirtualPanel().navigationTitle("虚拟显示器")
        case .stream: StreamingPanel().navigationTitle("画中画与串流")
        case .audio: AudioPanel().navigationTitle("声音")
        case .network: NetworkPanel().navigationTitle("局域网设备")
        case .shortcuts: ShortcutsPanel().navigationTitle("快捷键与启动")
        case nil: ContentUnavailableView("选择显示器", systemImage: "display")
        }
    }
}

private enum DetailTab: String, CaseIterable {
    case overview = "概览", scaling = "灵活缩放", hardware = "硬件", color = "色彩", advanced = "高级", report = "诊断"
}

private struct DisplayDetail: View {
    @EnvironmentObject var workspace: Workspace
    @State private var tab = DetailTab.overview
    let screen: DisplayInfo

    var body: some View {
        VStack(spacing: 0) {
            Picker("显示器选项", selection: $tab) {
                ForEach(DetailTab.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 520).padding(.top, 12)
            switch tab {
            case .overview: overview
            case .scaling: ScalingPanel(display: screen)
            case .hardware: HardwarePanel(displayID: screen.id)
            case .color: ColorPanel(displayID: screen.id)
            case .advanced: AdvancedPanel(displayID: screen.id)
            case .report: DiagnosticsPanel(displayID: screen.id)
            }
        }.background(Color(nsColor: .windowBackgroundColor))
    }

    private var overview: some View {
        Form {
            Section {
                HStack(spacing: 20) {
                    DisplayIllustration().frame(width: 116, height: 79)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(screen.name).font(.title2.weight(.semibold))
                        Text([screen.primary ? "主显示器" : "扩展显示器",
                              screen.current.hiDPI ? "HiDPI" : "标准", screen.current.rate]
                            .joined(separator: "  ·  "))
                        Text("渲染尺寸  " + screen.current.pixels).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("排列…") { workspace.page = .layout }
                }.padding(.vertical, 5)
            }
            Section("缩放") { ScaleControls(screen: screen) }
            Section {
                HardwareBrightness(screen: screen)
                LabeledContent("软件亮度") { Dimmer(screen: screen).frame(maxWidth: 345) }
                if workspace.screens.count > 1 {
                    Button("显示器组与同步…") { workspace.page = .groups }
                }
            } header: { Text("亮度") } footer: {
                Text("软件亮度仅调暗画面。退出应用时自动恢复。")
            }
        }.formStyle(.grouped)
    }
}

// MARK: - 用原生形状绘制屏幕缩略图，避免读取用户壁纸。
private struct DisplayIllustration: View {
    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 2)
                .fill(.linearGradient(colors: [.gray, .gray.opacity(0.35)], startPoint: .top, endPoint: .bottom))
                .frame(width: 24, height: 16)
            Capsule().fill(Color.gray).frame(width: 38, height: 2)
            ZStack {
                LinearGradient(colors: [.indigo, .blue, .cyan], startPoint: .bottomLeading, endPoint: .topTrailing)
                Ellipse().fill(.linearGradient(colors: [.mint, .blue.opacity(0.1)], startPoint: .top, endPoint: .bottom))
                    .rotationEffect(.degrees(-24)).offset(x: 30, y: 14)
                Ellipse().fill(.linearGradient(colors: [.white.opacity(0.6), .indigo], startPoint: .top, endPoint: .bottom))
                    .rotationEffect(.degrees(16)).offset(x: -20, y: 30)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(white: 0.12), lineWidth: 3))
            .padding(.bottom, 11)
        }.accessibilityHidden(true)
    }
}
