import Combine
import Foundation
@preconcurrency import UserNotifications

/// 页面通知的本地投递 + 最近记录（v0.9.8 件 ①-1）。
///
/// 只在 Desire 运行时送达；不实现 Web Push / Service Worker 后台推送。
/// 自动化/封闭实例不真正排系统通知，只记 recent（避免测试时弹用户横幅）。
@MainActor
final class WebNotificationCenter: ObservableObject {
    static let shared = WebNotificationCenter()

    struct Record: Identifiable, Equatable {
        let id: String
        let host: String
        let title: String
        let body: String
        let url: String
        let tag: String
        /// 收到消息的标签（点击时优先切回它；标签已关按 URL 回退）。
        let tabID: String
        let at: Date
    }

    @Published private(set) var recent: [Record] = []

    private let maxRecent = 50
    /// 每站点最近一分钟的投递时刻（限流；`clear()` 一并重置供诊断/测试）。
    private var deliveryTimes: [String: [Date]] = [:]

    private init() {}

    /// 返回是否真的接受（限流/总开关拒绝时 false，不产生记录）。
    @discardableResult
    func show(host: String, title: String, body: String,
              tag: String, url: String, id: String,
              tabID: String = "") -> Bool {
        let now = Date()
        guard WebNotificationCore.allowedToShow(
            host: host,
            rule: .allow,
            enabled: WebNotificationSettings.isEnabled,
            deliveredAt: deliveryTimes[host] ?? [],
            now: now) else { return false }

        deliveryTimes[host, default: []].append(now)
        deliveryTimes[host] = (deliveryTimes[host] ?? []).filter {
            now.timeIntervalSince($0) < 60
        }

        // tag 相同 = 替换旧通知（浏览器语义）。
        if let key = WebNotificationCore.tagKey(host: host, tag: tag) {
            let old = recent.filter {
                WebNotificationCore.tagKey(host: $0.host, tag: $0.tag) == key
            }
            for record in old {
                removeSystemNotification(identifier: identifier(for: record))
            }
            recent.removeAll {
                WebNotificationCore.tagKey(host: $0.host, tag: $0.tag) == key
            }
        }
        recent.removeAll { $0.id == id }
        recent.append(Record(id: id, host: host, title: title, body: body,
                             url: url, tag: tag, tabID: tabID, at: now))
        if recent.count > maxRecent { recent.removeFirst(recent.count - maxRecent) }

        // 测试/封闭实例只记录，不弹真实横幅（也不触发系统授权弹窗）。
        guard !StorageRoot.isOverridden,
              !CommandLine.arguments.contains("--automation") else { return true }
        let identifier = "desire.web." + host + "." + (tag.isEmpty ? id : tag)
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional:
                Self.schedule(identifier: identifier, title: title, body: body,
                              host: host, url: url, tag: tag, pageID: id)
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    guard granted else { return }
                    Self.schedule(identifier: identifier, title: title, body: body,
                                  host: host, url: url, tag: tag, pageID: id)
                }
            default:
                break
            }
        }
        return true
    }

    func close(id: String) {
        guard let record = recent.first(where: { $0.id == id }) else { return }
        recent.removeAll { $0.id == id }
        removeSystemNotification(identifier: identifier(for: record))
    }

    /// 清空诊断记录，同时重置限流窗口（供 E2E 连续用例）。
    func clear() {
        recent.removeAll()
        deliveryTimes.removeAll()
    }

    func bridgeRows() -> [[String: Any]] {
        recent.map {
            ["id": $0.id, "host": $0.host, "title": $0.title,
             "body": $0.body, "url": $0.url, "tag": $0.tag,
             "tabID": $0.tabID,
             "at": $0.at.timeIntervalSince1970]
        }
    }

    private func identifier(for record: Record) -> String {
        "desire.web." + record.host + "." + (record.tag.isEmpty ? record.id : record.tag)
    }

    private func removeSystemNotification(identifier: String) {
        guard !StorageRoot.isOverridden,
              !CommandLine.arguments.contains("--automation") else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }

    private nonisolated static func schedule(identifier: String, title: String,
                                             body: String, host: String,
                                             url: String, tag: String,
                                             pageID: String) {
        let content = UNMutableNotificationContent()
        content.title = title.isEmpty ? host : title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = "WEB_NOTIFICATION"
        content.userInfo = ["url": url, "host": host, "tag": tag,
                            "pageID": pageID]
        let request = UNNotificationRequest(identifier: identifier,
                                            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }
}
