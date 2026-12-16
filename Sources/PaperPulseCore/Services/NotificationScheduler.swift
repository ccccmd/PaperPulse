import Foundation
import UserNotifications

public final class NotificationScheduler: Sendable {
    public static let shared = NotificationScheduler()

    public init() {}

    /// 判断当前是否运行在具有合法 CFBundleIdentifier 的 .app 包内（避免命令行测试调用崩溃）
    public var isAppBundleAvailable: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app")
    }

    public func requestAuthorizationIfNeeded() async -> Bool {
        guard isAppBundleAvailable else { return false }
        do {
            return try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    /// 重新编排已关注会议、特刊以及个人在投返修的多级系统提醒（自动按 item.id 去重，并动态适配本地时区名称）
    public func rescheduleReminders(
        items: [TrackedDisplayItem],
        leadDays: [Int],
        now: Date = Date()
    ) async {
        guard isAppBundleAvailable else { return }
        let granted = await requestAuthorizationIfNeeded()
        guard granted else { return }

        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()

        var seenIDs = Set<String>()
        let uniqueUpcoming = items.filter { item in
            guard let target = item.targetDate, target > now else { return false }
            return seenIDs.insert(item.id).inserted
        }
        .sorted { ($0.targetDate ?? .distantFuture) < ($1.targetDate ?? .distantFuture) }

        var scheduledCount = 0
        for item in uniqueUpcoming {
            guard let target = item.targetDate else { continue }
            guard scheduledCount < 56 else { break }

            var offsetsInHours = leadDays.map { $0 * 24 }
            if !offsetsInHours.contains(3) {
                offsetsInHours.append(3)
            }

            let tzLabel = DeadlineTimeEngine.localTimeZoneLabel(for: target)
            for hoursBefore in offsetsInHours {
                let fireDate = target.addingTimeInterval(-Double(hoursBefore) * 3600.0)
                guard fireDate > now.addingTimeInterval(30) else { continue }

                let content = UNMutableNotificationContent()
                let yearSuffix = item.yearLabel.map { " \($0)" } ?? ""
                content.title = "[\(item.rank.badgeText)] \(item.abbr)\(yearSuffix) · \(item.milestoneKind.label)"
                let leadDesc = hoursBefore >= 24 ? "\(hoursBefore / 24) 天" : "\(hoursBefore) 小时"
                content.body = "距离\(item.milestoneKind.label)仅剩 \(leadDesc)（\(tzLabel) \(DeadlineTimeEngine.formatLocalDeadline(target))）"
                content.sound = .default

                let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireDate)
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                let reqID = "paperpulse-\(item.id)-\(hoursBefore)h"
                let req = UNNotificationRequest(identifier: reqID, content: content, trigger: trigger)
                try? await center.add(req)
                scheduledCount += 1
                if scheduledCount >= 56 { break }
            }
        }
    }

    /// 当后台刷新检测到新特刊、延期或新放榜日期时立即发送提醒
    public func postImmediateDiffNotices(_ notices: [FeedDiffNotice]) async {
        guard isAppBundleAvailable, !notices.isEmpty else { return }
        let granted = await requestAuthorizationIfNeeded()
        guard granted else { return }

        let center = UNUserNotificationCenter.current()
        for notice in notices.prefix(3) {
            let content = UNMutableNotificationContent()
            content.title = "CCF 动态更新 · \(notice.venueTitle)"
            content.body = notice.summary
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1.0, repeats: false)
            let req = UNNotificationRequest(identifier: "diff-\(notice.id)", content: content, trigger: trigger)
            try? await center.add(req)
        }
    }

    /// 一键发送测试横幅通知
    public func sendTestNotification(sampleText: String) async -> String {
        guard isAppBundleAvailable else {
            return "当前为开发命令行模式，打包为 PaperPulse.app 启动后即可弹窗提醒"
        }
        let granted = await requestAuthorizationIfNeeded()
        guard granted else {
            return "请在系统设置 > 通知 > PaperPulse 中允许横幅通知"
        }
        let content = UNMutableNotificationContent()
        content.title = "PaperPulse 截稿与放榜脉搏监控已就绪"
        content.body = sampleText
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1.0, repeats: false)
        let req = UNNotificationRequest(identifier: "test-\(UUID().uuidString)", content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(req)
        return "测试通知已推送至 macOS 通知中心"
    }
}
