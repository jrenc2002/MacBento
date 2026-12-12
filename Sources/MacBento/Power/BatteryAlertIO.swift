/**
 * [INPUT]: IOKit.ps 提供电源变更事件。UserNotifications 提供本地通知授权、提交和前台呈现。
 * [OUTPUT]: BatteryAlertIO 向 BatteryAlerts 提供可取消订阅、单次读数、权限核对与投递。测试可替换全部系统边界。
 * [POS]: Power 的系统入口。回调只转发变更信号，不持有页面或控制器。只有主动启用时才允许申请权限。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Combine
import Foundation
import IOKit.ps
import UserNotifications

@MainActor
struct BatteryAlertIO {
    var read: () -> BatterySnapshot
    var observe: (@escaping () -> Void) -> AnyCancellable?
    var authorized: (_ request: Bool) async throws -> Bool
    var post: (BatteryAlert, Int) async throws -> Void

    nonisolated private static let changed = Notification.Name("MacBento.PowerSourcesDidChange")

    static let system = BatteryAlertIO(read: { .current }, observe: { refresh in
        guard let source = IOPSNotificationCreateRunLoopSource({ _ in
            NotificationCenter.default.post(name: BatteryAlertIO.changed, object: nil)
        }, nil)?.takeRetainedValue() else { return nil }
        let subscription = NotificationCenter.default.publisher(for: changed).sink { _ in refresh() }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return AnyCancellable {
            subscription.cancel()
            CFRunLoopSourceInvalidate(source)
        }
    }, authorized: { request in
        let center = try notificationCenter()
        let settings = await center.notificationSettings()
        if request, settings.authorizationStatus == .notDetermined {
            return try await center.requestAuthorization(options: .alert)
        }
        return settings.authorizationStatus == .authorized
    }, post: { kind, percent in
        let center = try notificationCenter()
        let content = UNMutableNotificationContent()
        content.title = kind == .low ? "电量偏低" : "电量已达目标"
        content.body = kind == .low ? "电池剩余 \(percent)%，请接通电源。" : "电池已充至 \(percent)%。"
        let request = UNNotificationRequest(identifier: "MacBento.battery." + kind.rawValue,
                                            content: content, trigger: nil)
        try await center.add(request)
    })

    // 命令行裸程序没有应用身份。不要在这种环境调用系统通知中心。
    private static func notificationCenter() throws -> UNUserNotificationCenter {
        guard Bundle.main.bundleIdentifier != nil, Bundle.main.bundleURL.pathExtension == "app" else {
            throw CocoaError(.featureUnsupported)
        }
        let center = UNUserNotificationCenter.current()
        if center.delegate == nil { center.delegate = BatteryBanner.shared }
        return center
    }
}

// MARK: - 前台也显示电量提醒。系统保留专注模式和横幅设置的决定权。
private final class BatteryBanner: NSObject, UNUserNotificationCenterDelegate {
    static let shared = BatteryBanner()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
        completion(notification.request.identifier.hasPrefix("MacBento.battery.") ? [.banner, .list] : [])
    }
}
