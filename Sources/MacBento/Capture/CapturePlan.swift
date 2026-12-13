/**
 * [INPUT]: CaptureOptions 提供持久偏好。面板单独传递本次音源、录屏画质和显示器选择。
 * [OUTPUT]: CapturePlan 核对整屏目标并生成文件名与参数。仅面板直接录屏可指定音源、帧率或画面上限。
 * [POS]: 截屏和录屏共用的决策层。录入系统声音或自定画质时只走 ScreenCaptureKit，禁止退回系统命令。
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
    var wholeScreen: Bool { self == .captureScreen || self == .recordScreen }

    func title(on display: CaptureDisplay?) -> String {
        guard wholeScreen, display?.primary == false else { return title }
        return recording ? "录制此屏" : "截取此屏"
    }
}

enum CaptureError: LocalizedError {
    case selection, directory, fullScreen, unavailable, interrupted, displayChanged

    var errorDescription: String? {
        switch self {
        case .selection: "请在同一块屏幕上拖出至少 16 × 16 点的区域。"
        case .directory: "无法新建文件。请检查保存目录、磁盘空间与写入权限。"
        case .fullScreen: "请先退出 MacBento 全屏模式并关闭弹窗。"
        case .unavailable: "无法启动系统截屏工具。"
        case .interrupted: "已取消或未能保存。若反复失败，请检查系统的屏幕录制权限。"
        case .displayChanged: "整屏目标已变化或不可用。请重新选择显示器。"
        }
    }
}

// MARK: - 文件扩展名与系统工具共享格式标识。时限从实际录制开始计算，零表示手动停止。
struct CaptureOptions: Equatable {
    enum Format: String, CaseIterable {
        case png, jpeg = "jpg", tiff
        var title: String { self == .jpeg ? "JPEG" : rawValue.uppercased() }
    }

    static let durations = [0, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600]
    var format = Format.png
    var includePointer = false
    var includeShadow = true
    var duration = 0
    var showClicks = false

    var dictionary: [String: Any] {
        ["format": format.rawValue, "includePointer": includePointer,
         "includeShadow": includeShadow, "duration": duration, "showClicks": showClicks]
    }

    static func load(_ values: [String: Any]?) -> Self {
        var options = Self()
        guard let values else { return options }
        if let text = values["format"] as? String, let format = Format(rawValue: text) {
            options.format = format
        }
        if let pointer = values["includePointer"] as? Bool { options.includePointer = pointer }
        if let shadow = values["includeShadow"] as? Bool { options.includeShadow = shadow }
        if let clicks = values["showClicks"] as? Bool { options.showClicks = clicks }
        if let duration = values["duration"] as? Int, durations.contains(duration) { options.duration = duration }
        return options
    }
}

struct CapturePlan {
    enum Origin: Equatable {
        case quick
        case panel(microphone: Bool, systemAudio: Bool = false, quality: RecordingQuality = .init())
    }

    static let delays = [0, 3, 5, 10]
    let action: CaptureAction
    let delay: Int
    let clipboard: Bool
    let hideShades: Bool
    let usesMicrophone: Bool
    let usesSystemAudio: Bool
    let quality: RecordingQuality
    var usesStreamRecording: Bool { usesSystemAudio || quality != .init() }
    let display: CaptureDisplay?
    let options: CaptureOptions

    init(_ action: CaptureAction, delay: Int, clipboard: Bool, hideShades: Bool = false,
         options: CaptureOptions = CaptureOptions(), origin: Origin = .quick, display: CaptureDisplay? = nil) {
        self.action = action
        self.display = action.wholeScreen ? display : nil
        self.options = options
        if case let .panel(microphone, systemAudio, quality) = origin, action.recording {
            self.quality = quality
            usesMicrophone = microphone
            usesSystemAudio = systemAudio
        } else {
            quality = .init()
            usesMicrophone = false
            usesSystemAudio = false
        }
        self.delay = action != .captureToolbar && Self.delays.contains(delay) ? delay : 0
        let still = !action.recording && action != .captureToolbar
        self.clipboard = clipboard && still
        self.hideShades = hideShades && still
    }

    private var photoFormat: CaptureOptions.Format { clipboard ? .png : options.format }

    var directory: FileManager.SearchPathDirectory? {
        if action == .captureToolbar || clipboard { return nil }
        return action.recording ? .moviesDirectory : .picturesDirectory
    }

    func newFile(in folder: URL, id: UUID = UUID(), date: Date = Date()) throws -> URL {
        let stamp = date.ISO8601Format().replacingOccurrences(of: ":", with: "-")
        let name = (action.recording ? "录屏 " : "截屏 ") + stamp + " " + id.uuidString.prefix(8)
        let suffix = action.recording ? "mov" : photoFormat.rawValue
        let file = folder.appendingPathComponent(String(name)).appendingPathExtension(suffix)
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

    static func canCapture(_ area: CGRect) -> Bool {
        area.size.width >= 16 && area.size.height >= 16 &&
        [area.minX, area.minY, area.width, area.height].allSatisfy { Int32(exactly: $0) != nil }
    }

    func arguments(file: URL?, area: CGRect? = nil, displays: [CaptureDisplay] = []) throws -> [String] {
        guard !usesStreamRecording else { throw CaptureError.unavailable }
        if let display, !display.available(in: displays) { throw CaptureError.displayChanged }
        // 系统只保证 -D1 指向主屏。其余桌面按复核后的完整边界采集。
        let secondary = display.flatMap { $0.primary ? nil : Self.rectangle($0.frame) }
        var flags: [String]
        switch action {
        case .captureScreen:
            flags = [secondary ?? "-m"]
            if options.includePointer { flags.append("-C") }
        case .captureArea: flags = ["-i", "-s"]
        case .captureWindow: flags = options.includeShadow ? ["-i", "-w"] : ["-i", "-w", "-o"]
        case .recordScreen: flags = ["-v", secondary ?? "-D1"]
        case .recordArea:
            guard let area, Self.canCapture(area) else { throw CaptureError.selection }
            flags = ["-v", Self.rectangle(area)]
        case .captureToolbar:
            return ["-i", "-U", "-p"]
        }
        if action.recording {
            if options.showClicks { flags.append("-k") }
            if usesMicrophone { flags.append("-g") }
            if options.duration > 0 { flags += ["-V", String(options.duration)] }
        } else {
            flags += ["-t", photoFormat.rawValue]
        }
        if clipboard { return flags + ["-c"] }
        guard let file, file.isFileURL else { throw CaptureError.directory }
        return flags + [file.path]
    }

    private static func rectangle(_ area: CGRect) -> String {
        "-R\(Int(area.minX)),\(Int(area.minY)),\(Int(area.width)),\(Int(area.height))"
    }
}
