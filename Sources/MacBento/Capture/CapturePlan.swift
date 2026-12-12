/**
 * [INPUT]: 面板或快捷键提供动作、延时、截屏目的地和遮罩偏好。录屏选框给出屏幕坐标。
 * [OUTPUT]: CapturePlan 为直接截屏选择遮罩策略并生成参数数组。已有文件不得交给系统覆盖。
 * [POS]: 截屏和录屏共用的决策层。选择区域和启动系统进程由上层负责。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

enum CaptureAction: String, CaseIterable {
    case captureScreen, captureArea, captureWindow, recordScreen, recordArea, captureToolbar

    var title: String {
        switch self {
        case .captureScreen: "截取主屏"
        case .captureArea: "截取选区"
        case .captureWindow: "截取窗口"
        case .recordScreen: "录制主屏"
        case .recordArea: "录制选区"
        case .captureToolbar: "系统截屏工具栏"
        }
    }

    var recording: Bool { self == .recordScreen || self == .recordArea }
}

enum CaptureError: LocalizedError {
    case selection, directory, fullScreen, unavailable, interrupted

    var errorDescription: String? {
        switch self {
        case .selection: "请在同一块屏幕上拖出至少 16 × 16 点的区域。"
        case .directory: "无法新建文件。请检查保存目录、磁盘空间与写入权限。"
        case .fullScreen: "请先退出 MacBento 全屏模式并关闭弹窗。"
        case .unavailable: "无法启动系统截屏工具。"
        case .interrupted: "已取消或未能保存。若反复失败，请检查系统的屏幕录制权限。"
        }
    }
}

struct CapturePlan {
    static let delays = [0, 3, 5, 10]
    let action: CaptureAction
    let delay: Int
    let clipboard: Bool
    let hideShades: Bool

    init(_ action: CaptureAction, delay: Int, clipboard: Bool, hideShades: Bool = false) {
        self.action = action
        self.delay = action != .captureToolbar && Self.delays.contains(delay) ? delay : 0
        let still = !action.recording && action != .captureToolbar
        self.clipboard = clipboard && still
        self.hideShades = hideShades && still
    }

    var directory: FileManager.SearchPathDirectory? {
        if action == .captureToolbar || clipboard { return nil }
        return action.recording ? .moviesDirectory : .picturesDirectory
    }

    func newFile(in folder: URL, id: UUID = UUID(), date: Date = Date()) throws -> URL {
        let stamp = date.ISO8601Format().replacingOccurrences(of: ":", with: "-")
        let name = (action.recording ? "录屏 " : "截屏 ") + stamp + " " + id.uuidString.prefix(8)
        let file = folder.appendingPathComponent(String(name)).appendingPathExtension(action.recording ? "mov" : "png")
        guard !FileManager.default.fileExists(atPath: file.path) else { throw CaptureError.directory }
        return file
    }

    // MARK: - 鼠标坐标以选框左上角为原点。裁掉越界部分，保留偶数尺寸供视频编码。
    static func area(from start: CGPoint, to end: CGPoint, on screen: CGRect, primaryTop: CGFloat) -> CGRect? {
        let drag = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                          width: abs(end.x - start.x), height: abs(end.y - start.y))
        let crop = drag.intersection(CGRect(origin: .zero, size: screen.size))
        guard !crop.isNull else { return nil }
        let x = ceil(crop.minX), y = ceil(crop.minY)
        let width = floor((crop.maxX - x) / 2) * 2, height = floor((crop.maxY - y) / 2) * 2
        guard width >= 16, height >= 16 else { return nil }
        return CGRect(x: screen.minX + x, y: primaryTop - screen.maxY + y, width: width, height: height)
    }

    func arguments(file: URL?, area: CGRect? = nil) throws -> [String] {
        var options: [String]
        switch action {
        case .captureScreen: options = ["-m"]
        case .captureArea: options = ["-i", "-s"]
        case .captureWindow: options = ["-i", "-w"]
        case .recordScreen: options = ["-v", "-D1"]
        case .recordArea:
            guard let area, area.size.width >= 16, area.size.height >= 16,
                  [area.minX, area.minY, area.width, area.height].allSatisfy({ Int32(exactly: $0) != nil }) else {
                throw CaptureError.selection
            }
            options = ["-v", "-R\(Int(area.minX)),\(Int(area.minY)),\(Int(area.width)),\(Int(area.height))"]
        case .captureToolbar:
            return ["-i", "-U", "-p"]
        }
        if !action.recording { options += ["-t", "png"] }
        if clipboard { return options + ["-c"] }
        guard let file, file.isFileURL else { throw CaptureError.directory }
        return options + [file.path]
    }
}
