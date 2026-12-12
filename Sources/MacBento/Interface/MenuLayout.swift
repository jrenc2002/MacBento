/**
 * [INPUT]: 快捷键与启动页写入本地偏好。AppKit 在每次打开弹窗时读取布局。
 * [OUTPUT]: MenuLayout 决定可选行的显示时机。MenuIcon 向状态栏提供系统图标。
 * [POS]: 设置与菜单共用选项。输入源和色彩收藏按屏判断。选屏、内屏恢复、模式确认和退出始终保留。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

enum QuickItem: String, CaseIterable {
    case battery, tools, hardware, combined, dimmer, scale, resolution, rate, favorites, profiles, inputs, volume

    var title: String {
        switch self {
        case .battery: "电池电量"
        case .tools: "常用工具"
        case .hardware: "硬件亮度"
        case .combined: "组合亮度"
        case .dimmer: "软件亮度"
        case .scale: "显示缩放"
        case .resolution: "分辨率"
        case .rate: "刷新率"
        case .favorites: "收藏的模式"
        case .profiles: "色彩收藏"
        case .inputs: "自定输入源"
        case .volume: "输出音量"
        }
    }
}

struct MenuLayout: Equatable {
    enum Visibility: String, CaseIterable {
        case always, expanded, hidden

        var title: String {
            switch self {
            case .always: "常显"
            case .expanded: "展开"
            case .hidden: "隐藏"
            }
        }
    }

    private static let key = "menu.rows"
    private var choices: [QuickItem: Visibility] = [:]

    subscript(item: QuickItem) -> Visibility {
        get { choices[item] ?? .always }
        set { choices[item] = newValue == .always ? nil : newValue }
    }

    var hasMore: Bool { choices.values.contains(.expanded) }

    func shows(_ item: QuickItem, expanded: Bool) -> Bool {
        switch self[item] {
        case .always: true
        case .expanded: expanded
        case .hidden: false
        }
    }

    static func load(from defaults: UserDefaults = .standard) -> Self {
        var result = Self()
        for (key, value) in defaults.dictionary(forKey: key) ?? [:] {
            guard let item = QuickItem(rawValue: key), let raw = value as? String,
                  let choice = Visibility(rawValue: raw) else { continue }
            result[item] = choice
        }
        return result
    }

    func save(to defaults: UserDefaults = .standard) {
        if choices.isEmpty {
            defaults.removeObject(forKey: Self.key)
        } else {
            defaults.set(Dictionary(uniqueKeysWithValues: choices.map { ($0.key.rawValue, $0.value.rawValue) }),
                         forKey: Self.key)
        }
    }
}

enum MenuIcon: String, CaseIterable {
    case grid = "square.grid.2x2", display, sliders = "slider.horizontal.3"
    case tools = "wrench.and.screwdriver", bolt

    static let key = "menu.icon"
    static let changed = Notification.Name("MacBento.MenuIconChanged")

    var title: String {
        switch self {
        case .grid: "方格"
        case .display: "显示器"
        case .sliders: "调节"
        case .tools: "工具"
        case .bolt: "闪电"
        }
    }
}

// MARK: - 图标立即更新。每次打开菜单只用一份布局，避免调整控件时行位置改变。
struct MenuLayoutSection: View {
    @AppStorage(MenuIcon.key) private var icon: MenuIcon = .grid
    @State private var layout = MenuLayout.load()
    @State var expanded = false

    var body: some View {
        Section("菜单栏") {
            Picker("菜单栏图标", selection: $icon) {
                ForEach(MenuIcon.allCases, id: \.self) { item in
                    Image(systemName: item.rawValue).accessibilityLabel(item.title).help(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: icon) { NotificationCenter.default.post(name: MenuIcon.changed, object: nil) }

            DisclosureGroup("自定左键菜单", isExpanded: $expanded) {
                ForEach(QuickItem.allCases, id: \.self) { item in
                    LabeledContent(item.title) {
                        Picker(item.title, selection: $layout[item]) {
                            ForEach(MenuLayout.Visibility.allCases, id: \.self) { choice in
                                Text(choice.title).tag(choice)
                            }
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 212)
                    }
                }
                HStack {
                    Text("点菜单箭头显示“展开”项。下次打开时生效。右键菜单保持不变。")
                        .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("恢复默认布局") { layout = MenuLayout() }
                        .disabled(layout == MenuLayout())
                }
            }
            .onChange(of: layout) { layout.save() }
        }
    }
}
