/**
 * [INPUT]: 分屏控制器指定进程和目标。WindowTile 校验矩形。辅助功能提供窗口身份和状态。
 * [OUTPUT]: WindowAccess 只操作指定窗口。按主屏左上角的全局点坐标回读结果，失败时尝试还原。
 * [POS]: Tiling 的系统边界。只有明确请求授权才提示用户。WindowPlacement 独立验证跨屏和还原流程。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import ApplicationServices
import Foundation

private enum WindowAccessError: String, LocalizedError {
    case permission = "请先为 MacBento 开启辅助功能权限。"
    case missing = "找不到可分屏的窗口。"
    case busy = "应用未响应，请稍后重试。"
    case minimized = "请先展开已最小化的窗口。"
    case fullScreen = "请先退出全屏。"
    case unsupported = "这个窗口不支持分屏。"
    case invalid = "分屏区域无效。"
    case constrained = "应用限制了窗口的位置或尺寸。"
    case rollback = "分屏失败，无法确认窗口已还原。"

    var errorDescription: String? { rawValue }

    static func check(_ status: AXError) throws {
        switch status {
        case .success: return
        case .apiDisabled: throw Self.permission
        case .invalidUIElement, .noValue: throw Self.missing
        case .cannotComplete: throw Self.busy
        default: throw Self.unsupported
        }
    }
}

// MARK: - 窗口定位。跨屏后目标屏的尺寸限制才会生效，最多补写一次。
@MainActor
struct WindowPlacement {
    enum Change: Equatable {
        case size(CGSize)
        case position(CGPoint)

        var key: CFString {
            switch self {
            case .size: kAXSizeAttribute as CFString
            case .position: kAXPositionAttribute as CFString
            }
        }

        func encode() throws -> AXValue {
            let value: AXValue?
            switch self {
            case .size(var size): value = AXValueCreate(.cgSize, &size)
            case .position(var point): value = AXValueCreate(.cgPoint, &point)
            }
            guard let value else { throw WindowAccessError.invalid }
            return value
        }
    }

    let read: () throws -> CGRect
    let checkWritable: (Change) throws -> Void
    let write: (Change) throws -> Void

    private func changes(from current: CGRect, to target: CGRect) -> [Change] {
        // 分数点坐标在不同缩放率下允许一屏幕点的取整差。
        var result: [Change] = []
        if abs(current.width - target.width) > 1 || abs(current.height - target.height) > 1 {
            result.append(.size(target.size))
        }
        if abs(current.minX - target.minX) > 1 || abs(current.minY - target.minY) > 1 {
            result.append(.position(target.origin))
        }
        return result
    }

    private func adjust(_ pending: [Change], to target: CGRect) throws -> CGRect {
        try pending.forEach(write)
        let actual = try read()
        let correction = changes(from: actual, to: target)
        guard !correction.isEmpty else { return actual }
        try correction.forEach(write)
        let result = try read()
        guard changes(from: result, to: target).isEmpty else { throw WindowAccessError.constrained }
        return result
    }

    func apply(_ target: CGRect) throws -> CGRect {
        guard WindowTile.isUsable(target) else { throw WindowAccessError.invalid }
        let original = try read()
        let pending = changes(from: original, to: target)
        guard !pending.isEmpty else { return original }
        try pending.forEach(checkWritable)
        do {
            return try adjust(pending, to: target)
        } catch {
            // 只还原实际改变的属性。若窗口已关闭或进入全屏，保留失败状态。
            do {
                let undo = changes(from: try read(), to: original)
                if !undo.isEmpty { _ = try adjust(undo, to: original) }
            } catch { throw WindowAccessError.rollback }
            throw error
        }
    }
}

// MARK: - 只向选定应用和窗口发送请求，不更改整个进程的辅助功能超时。
@MainActor
final class WindowAccess {
    private let window: AXUIElement
    private static let timeout: Float = 0.25
    private static let attributes = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXMinimizedAttribute, "AXFullScreen",
        kAXPositionAttribute, kAXSizeAttribute
    ]

    private init(window: AXUIElement) { self.window = window }

    static var trusted: Bool { AXIsProcessTrusted() }

    static func requestAccess() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    static func focused(pid: pid_t) throws -> WindowAccess {
        guard trusted else { throw WindowAccessError.permission }
        guard pid > 0 else { throw WindowAccessError.missing }
        let app = AXUIElementCreateApplication(pid)
        try WindowAccessError.check(AXUIElementSetMessagingTimeout(app, timeout))
        var value: CFTypeRef?
        var status = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value)
        // 工具页获得焦点时，上一应用仍可能提供主窗口。
        if status == .noValue || status == .attributeUnsupported {
            status = AXUIElementCopyAttributeValue(app, kAXMainWindowAttribute as CFString, &value)
        }
        try WindowAccessError.check(status)
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { throw WindowAccessError.missing }
        let element = value as! AXUIElement
        var owner: pid_t = 0
        try WindowAccessError.check(AXUIElementGetPid(element, &owner))
        guard owner == pid else { throw WindowAccessError.missing }
        try WindowAccessError.check(AXUIElementSetMessagingTimeout(element, timeout))
        return WindowAccess(window: element)
    }

    func isSameWindow(as other: WindowAccess) -> Bool { CFEqual(window, other.window) }

    func frame() throws -> CGRect {
        var values: CFArray?
        try WindowAccessError.check(AXUIElementCopyMultipleAttributeValues(
            window, Self.attributes as CFArray, [], &values
        ))
        guard let values else { throw WindowAccessError.missing }
        return try Self.decode(values as [AnyObject])
    }

    static func decode(_ values: [AnyObject]) throws -> CGRect {
        guard values.count == attributes.count else { throw WindowAccessError.unsupported }
        // 系统允许部分属性缺失。只忽略可选状态的缺项，通信失败仍应终止。
        for item in values where CFGetTypeID(item) == AXValueGetTypeID() {
            let value = item as! AXValue
            var error = AXError.failure
            if AXValueGetType(value) == .axError, AXValueGetValue(value, .axError, &error),
               error != .attributeUnsupported, error != .noValue {
                try WindowAccessError.check(error)
            }
        }
        guard values[0] as? String == kAXWindowRole else { throw WindowAccessError.unsupported }
        if let subrole = values[1] as? String, subrole != kAXStandardWindowSubrole {
            throw WindowAccessError.unsupported
        }
        if values[2] as? Bool == true { throw WindowAccessError.minimized }
        if values[3] as? Bool == true { throw WindowAccessError.fullScreen }
        var result = CGRect.zero
        guard CFGetTypeID(values[4]) == AXValueGetTypeID(), CFGetTypeID(values[5]) == AXValueGetTypeID(),
              AXValueGetValue(values[4] as! AXValue, .cgPoint, &result.origin),
              AXValueGetValue(values[5] as! AXValue, .cgSize, &result.size),
              WindowTile.isUsable(result) else { throw WindowAccessError.unsupported }
        return result
    }

    func place(_ frame: CGRect) throws -> CGRect {
        let placement = WindowPlacement(read: self.frame, checkWritable: { [window] change in
            var writable = DarwinBoolean(false)
            try WindowAccessError.check(AXUIElementIsAttributeSettable(window, change.key, &writable))
            guard writable.boolValue else { throw WindowAccessError.unsupported }
        }, write: { [window] change in
            try WindowAccessError.check(AXUIElementSetAttributeValue(window, change.key, try change.encode()))
        })
        return try placement.apply(frame)
    }
}
