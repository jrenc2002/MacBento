/**
 * [INPUT]: ProfileFavorites 提供五个收藏位。调用方复核桌面、当前配置及其他试用状态。
 * [OUTPUT]: ProfileQuickChoice 选出可试用的配置。ProfileTrial 按截止时间与当前配置决定保留或撤回。
 * [POS]: 菜单与快捷键共用同一选屏结果。独立确认窗和调色页共用 ColorController 的唯一倒计时。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import SwiftUI

enum ProfileQuickChoice: Equatable {
    case slot(Int), next, previous

    enum Issue: LocalizedError {
        case busy, changed, empty, current

        var errorDescription: String? {
            switch self {
            case .busy: "有显示设置正在试用或读取。请稍后再试。"
            case .changed: "无法确认原屏幕、收藏或当前配置。请重新选择。"
            case .empty: "没有可用的色彩配置。请先在这台显示器的“色彩”页收藏。"
            case .current: "这台显示器已在使用该配置。"
            }
        }
    }

    struct Source: Equatable {
        let selection: ProfileSelection
        let file: URL?
    }

    // MARK: - 未收藏时不枚举系统配置。异步返回后，放弃已失效的选择。
    @MainActor
    func prepare(in favorites: ProfileFavorites, blocked: () -> Bool, source: () -> Source?,
                 installed: () async -> [DisplayProfile]) async throws -> (original: ProfileSelection, profile: DisplayProfile) {
        try Task.checkCancellation()
        guard !blocked() else { throw Issue.busy }
        if case let .slot(id) = self, !ProfileFavorites.slots.contains(id) { throw ProfileFavorites.Issue.invalidSlot }
        let saved = favorites.urls()
        if case let .slot(id) = self, saved[id] == nil { throw Issue.empty }
        guard !saved.isEmpty else { throw Issue.empty }
        guard let before = source() else { throw Issue.changed }
        guard before.selection.isReadable else { throw ProfileFavorites.Issue.cannotRestore }

        let profiles = await installed()
        try Task.checkCancellation()
        guard !blocked() else { throw Issue.busy }
        guard saved == favorites.urls(), before == source() else { throw Issue.changed }
        let rows = favorites.rows(installed: profiles, current: before.file)
        return (before.selection, try target(in: rows))
    }

    private func target(in rows: [ProfileFavorites.Row]) throws -> DisplayProfile {
        if case let .slot(id) = self {
            guard let row = rows.first(where: { $0.id == id }), let profile = row.profile else {
                throw ProfileFavorites.Issue.unavailable
            }
            guard !row.isCurrent else { throw Issue.current }
            return profile
        }

        // 同一文件可以占多个槽位。循环仅保留首次出现的位置，避免在重复收藏间来回跳。
        var paths = Set<String>()
        let choices = rows.filter { row in
            guard let profile = row.profile else { return false }
            return paths.insert(profile.id.resolvingSymlinksInPath().path).inserted
        }
        guard !choices.isEmpty else { throw Issue.empty }
        let index: Int
        if let position = choices.firstIndex(where: { $0.isCurrent }) {
            guard choices.count > 1 else { throw Issue.current }
            let step = self == .next ? 1 : -1
            index = (position + step + choices.count) % choices.count
        } else {
            index = self == .next ? 0 : choices.count - 1
        }
        guard let profile = choices[index].profile else { throw Issue.empty }
        return profile
    }
}

// MARK: - 还原前核对试用配置。用户从其他应用选中的第三份配置始终优先。
struct ProfileTrial {
    static let duration = 15
    let original: ProfileSelection
    let candidate: ProfileSelection
    let deadline: ContinuousClock.Instant

    enum Decision: Equatable {
        case leave, unknown, restore(ProfileSelection)
    }

    func decision(keep: Bool, sameScreen: Bool, current: ProfileSelection?,
                  at instant: ContinuousClock.Instant = .now) -> Decision {
        guard let current else { return .unknown }
        guard current.matches(candidate) else { return .leave }
        if keep, sameScreen, instant < deadline, candidate.isReadable { return .leave }
        return .restore(original.isReadable ? original : .factory)
    }
}

@MainActor
struct ProfileTrialControls: View {
    @ObservedObject var controller: ColorController

    var body: some View {
        HStack {
            Text("\(controller.seconds) 秒后恢复原配置").monospacedDigit()
            Spacer()
            Button("立即恢复") { controller.finishTrial(keep: false) }
            Button("保留配置") { controller.finishTrial(keep: true) }.buttonStyle(.borderedProminent)
        }
    }
}

@MainActor
struct ProfileQuickConfirmation: View {
    let displayName: String
    let profileName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("保留「\(displayName)」的色彩配置？", systemImage: "paintpalette")
                .font(.headline).lineLimit(2)
            Text(verbatim: profileName).lineLimit(2).truncationMode(.middle).help(profileName)
            ProfileTrialControls(controller: .shared)
        }
        .frame(width: 350).padding(18)
    }

    func present() -> NSPanel {
        let content = NSHostingView(rootView: self)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: content.fittingSize),
                            styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = "色彩配置试用"
        panel.contentView = content
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.center()
        panel.orderFrontRegardless()
        return panel
    }
}
