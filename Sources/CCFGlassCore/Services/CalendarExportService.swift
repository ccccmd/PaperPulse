import Foundation
import EventKit

public enum CalendarExportError: LocalizedError {
    case missingDeadlineDate
    case permissionDenied

    public var errorDescription: String? {
        switch self {
        case .missingDeadlineDate:
            return "该常年滚动期刊暂无固定截止时间，请先添加具体特刊或返修节点"
        case .permissionDenied:
            return "未授予日历写入权限，请在系统设置 > 隐私与安全性 > 日历中开启权限，或使用 .ics 文件导出"
        }
    }
}

public enum CalendarExportService {

    /// 生成符合 RFC 5545 规范的 .ics 日历内容（含提前 7天 / 1天 / 3小时 三重提醒）
    public static func generateICS(for items: [TrackedDisplayItem], generatedAt: Date = Date()) -> String {
        let utcFormatter = DateFormatter()
        utcFormatter.calendar = Calendar(identifier: .gregorian)
        utcFormatter.locale = Locale(identifier: "en_US_POSIX")
        utcFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        utcFormatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"

        let stamp = utcFormatter.string(from: generatedAt)
        var lines: [String] = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//CCFGlass//macOS Academic Deadline Monitor//CN",
            "CALSCALE:GREGORIAN",
            "METHOD:PUBLISH",
            "X-WR-CALNAME:CCF 学术截稿与放榜日历"
        ]

        for item in items {
            guard let targetDate = item.targetDate else { continue }
            let startDate = targetDate.addingTimeInterval(-3600) // 截止前 1 小时时段标记
            let dtStart = utcFormatter.string(from: startDate)
            let dtEnd = utcFormatter.string(from: targetDate)

            let yearSuffix = item.yearLabel.map { " \($0)" } ?? ""
            let summary = escapeICS("[\(item.rank.badgeText)] \(item.abbr)\(yearSuffix) · \(item.milestoneKind.label)")

            var descParts: [String] = [
                "名称：\(item.fullName)",
                "领域：\(item.domain.fullName) (\(item.rank.badgeText))",
                "节点：\(item.milestoneKind.label)",
                "本地截止时间：\(DeadlineTimeEngine.formatLocalDeadline(targetDate))",
                "原始时区：\(item.rawTimezone ?? "AoE")"
            ]
            if let comment = item.roundComment, !comment.isEmpty {
                descParts.append("轮次备注：\(comment)")
            }
            descParts.append("官网链接：\(item.cfpLink ?? item.link)")
            let description = escapeICS(descParts.joined(separator: "\n"))
            let uid = "\(item.id)@ccfglass.macos.app"

            lines.append("BEGIN:VEVENT")
            lines.append("UID:\(uid)")
            lines.append("DTSTAMP:\(stamp)")
            lines.append("DTSTART:\(dtStart)")
            lines.append("DTEND:\(dtEnd)")
            lines.append("SUMMARY:\(summary)")
            lines.append("DESCRIPTION:\(description)")
            if let place = item.place, !place.isEmpty {
                lines.append("LOCATION:\(escapeICS(place))")
            }
            if let url = URL(string: item.cfpLink ?? item.link) {
                lines.append("URL:\(url.absoluteString)")
            }

            // 提前 7天、1天、3小时提醒
            for trigger in ["-P7D", "-P1D", "-PT3H"] {
                lines.append("BEGIN:VALARM")
                lines.append("TRIGGER:\(trigger)")
                lines.append("ACTION:DISPLAY")
                lines.append("DESCRIPTION:\(summary)")
                lines.append("END:VALARM")
            }
            lines.append("END:VEVENT")
        }

        lines.append("END:VCALENDAR")
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    /// 原生写入 macOS Apple Calendar
    public static func syncToAppleCalendar(item: TrackedDisplayItem) async throws -> String {
        guard let targetDate = item.targetDate else {
            throw CalendarExportError.missingDeadlineDate
        }
        let store = EKEventStore()
        let granted: Bool
        if #available(macOS 14.0, *) {
            granted = try await store.requestWriteOnlyAccessToEvents()
        } else {
            granted = try await store.requestAccess(to: .event)
        }
        guard granted else {
            throw CalendarExportError.permissionDenied
        }

        let event = EKEvent(eventStore: store)
        let yearSuffix = item.yearLabel.map { " \($0)" } ?? ""
        event.title = "[\(item.rank.badgeText)] \(item.abbr)\(yearSuffix) · \(item.milestoneKind.label)"
        event.startDate = targetDate.addingTimeInterval(-3600)
        event.endDate = targetDate
        event.calendar = store.defaultCalendarForNewEvents
        if let place = item.place, !place.isEmpty {
            event.location = place
        }
        if let url = URL(string: item.cfpLink ?? item.link) {
            event.url = url
        }
        event.notes = "\(item.fullName)\n领域：\(item.domain.fullName)\n时区：\(item.rawTimezone ?? "AoE")"
        event.addAlarm(EKAlarm(relativeOffset: -7 * 86400))
        event.addAlarm(EKAlarm(relativeOffset: -1 * 86400))
        event.addAlarm(EKAlarm(relativeOffset: -3 * 3600))

        try store.save(event, span: .thisEvent)
        return "已同步至 macOS 日历：\(item.abbr)\(yearSuffix)"
    }

    private static func escapeICS(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
    }
}
