/**
 * [INPUT]: 电源页、显示器高级页和右键菜单按需取用 AwakeSession。显示器提供 UUID 与名称。
 * [OUTPUT]: AwakeControls 展示限时与全局设置。DisplayAwakeToggle 只改选中屏幕的规则。
 * [POS]: Power 的原生界面。显示实际生效范围，保留结束单次请求和清除全部偏好的独立入口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

struct AwakeControls: View {
    @ObservedObject var session: AwakeSession
    @State private var scope = AwakeScope.displays
    @State private var length = AwakeLength.hour
    @State private var confirmClear = false

    var body: some View {
        Section {
            HStack {
                Label(session.status, systemImage: session.active == nil ? "cup.and.saucer" : "cup.and.saucer.fill")
                    .foregroundStyle(session.active == nil ? Color.secondary : Color.accentColor)
                Spacer()
                if session.hasRequests {
                    Button("清除全部…") { confirmClear = true }
                }
            }
            if let error = session.error {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    Spacer()
                    Button("重试") { session.refresh() }
                }
            }
            if let temporary = session.temporary {
                LabeledContent {
                    Button("结束本次") { session.endTemporary() }
                } label: {
                    Text("本次 · " + temporary.scope.rawValue)
                    if let end = temporary.end {
                        Text("预计结束于 " + end.formatted(date: .abbreviated, time: .shortened))
                    } else {
                        Text(temporary.length.title)
                    }
                }
            }
            Picker("临时防休眠", selection: $scope) {
                ForEach(AwakeScope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            HStack {
                Picker("持续时间", selection: $length) {
                    ForEach(AwakeLength.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Button(session.temporary == nil ? "开始" : "重新开始") { session.start(scope, for: length) }
                    .buttonStyle(.borderedProminent)
            }
            Toggle("每次运行时让 Mac 和显示器防休眠",
                   isOn: Binding(get: { session.always }, set: session.setAlways))
            ForEach(session.displays.keys.sorted(), id: \.self) { uuid in
                LabeledContent {
                    Button("移除") { session.setDisplay(uuid, name: nil) }
                } label: {
                    Text(session.displays[uuid] ?? uuid).lineLimit(1).help(uuid)
                    Text(session.matched.contains(uuid) ? "已连接 · 防休眠请求已开启" : "等待此屏幕单独匹配")
                }
            }
        } header: {
            Text("防休眠")
        } footer: {
            Text("仅阻止空闲休眠。选“仅 Mac”时屏幕仍可自动熄灭。全局或按屏规则生效时会保持亮屏。主动睡眠和模拟合盖仍按原设置执行。")
        }
        .confirmationDialog("结束临时防休眠并清除所有屏幕规则和全局开关？", isPresented: $confirmClear) {
            Button("全部清除", role: .destructive) { session.clear() }
            Button("取消", role: .cancel) {}
        }
    }
}

struct DisplayAwakeToggle: View {
    let display: DisplayInfo
    @ObservedObject var session: AwakeSession

    var body: some View {
        Toggle(isOn: Binding(get: { session.displays[display.uuid] != nil }, set: {
            session.setDisplay(display.uuid, name: $0 ? display.name : nil)
        })) {
            Text("连接此屏幕时防休眠")
            Text("只要此屏幕在线且身份唯一，Mac 和所有显示器都会请求保持唤醒。")
        }
        if let error = session.error {
            Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        }
    }
}

// MARK: - 菜单项只在右键弹出时创建。直接操作临时请求，不改变全局与按屏偏好。
@MainActor
extension AwakeSession {
    func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: active == nil ? "临时防休眠" : status, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: item.title)
        if let temporary {
            let time = temporary.end?.formatted(date: .omitted, time: .shortened) ?? temporary.length.title
            menu.addItem(withTitle: "结束本次 · \(temporary.scope.rawValue) · \(time)",
                         action: #selector(stopFromMenu), keyEquivalent: "").target = self
            menu.addItem(.separator())
        }
        for scope in AwakeScope.allCases {
            let choice = menu.addItem(withTitle: scope.rawValue, action: nil, keyEquivalent: "")
            let times = NSMenu(title: scope.rawValue)
            for length in AwakeLength.allCases {
                let row = times.addItem(withTitle: length.title, action: #selector(startFromMenu(_:)), keyEquivalent: "")
                row.representedObject = (scope, length)
                row.target = self
            }
            choice.submenu = times
        }
        item.submenu = menu
        return item
    }

    @objc private func stopFromMenu() { endTemporary() }

    @objc private func startFromMenu(_ sender: NSMenuItem) {
        guard let (scope, length) = sender.representedObject as? (AwakeScope, AwakeLength) else { return }
        start(scope, for: length)
        if let error {
            let alert = NSAlert()
            alert.messageText = error
            alert.runModal()
        }
    }
}
