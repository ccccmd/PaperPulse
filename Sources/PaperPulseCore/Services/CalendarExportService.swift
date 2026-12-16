import Foundation
import EventKit

public enum CalendarExportError: LocalizedError {
    case missingDeadlineDate
    case permissionDenied
    case noWritableCalendar

    public var errorDescription: String? {
        switch self {
        case .missingDeadlineDate:
            return "该常年滚动期刊暂无固定截止时间，请先添加具体特刊或返修节点"
        case .permissionDenied:
            return "未授予日历写入权限，请在系统设置 > 隐私与安全性 > 日历中开启权限，或使用 .ics 文件导出"
        case .noWritableCalendar:
            return "未检测到可写入的默认 macOS 日历账户，已自动切换为 .ics 文件导出"
        }
    }
}

public enum CalendarExportService {

    /// 生成严格符合 RFC 5545 规范（含 75 字节 UTF-8 安全折行与 UID 去重）的 .ics 日历内容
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
            "PRODID:-//PaperPulse//macOS Academic Deadline & Submission Pulse//CN",
            "CALSCALE:GREGORIAN",
            "METHOD:PUBLISH",
            "X-WR-CALNAME:CCF 学术截稿与放榜日历"
        ]

        var seenIDs = Set<String>()
        for item in items {
            guard seenIDs.insert(item.id).inserted,
                  let targetDate = item.targetDate else { continue }
            let startDate = targetDate.addingTimeInterval(-3600)
            let dtStart = utcFormatter.string(from: startDate)
            let dtEnd = utcFormatter.string(from: targetDate)

            let yearSuffix = item.yearLabel.map { " \($0)" } ?? ""
            let summary = escapeICS("[\(item.rank.badgeText)] \(item.abbr)\(yearSuffix) · \(item.milestoneKind.label)")
            let tzLabel = DeadlineTimeEngine.localTimeZoneLabel(for: targetDate)

            var descParts: [String] = [
                "名称：\(item.fullName)",
                "领域：\(item.domain.fullName) (\(item.rank.badgeText))",
                "节点：\(item.milestoneKind.label)",
                "\(tzLabel)：\(DeadlineTimeEngine.formatLocalDeadline(targetDate))",
                "原始时区：\(item.rawTimezone ?? "AoE")"
            ]
            if let comment = item.roundComment, !comment.isEmpty {
                descParts.append("轮次备注：\(comment)")
            }
            descParts.append("官网链接：\(item.cfpLink ?? item.link)")
            let description = escapeICS(descParts.joined(separator: "\n"))
            let uid = "\(item.id)@paperpulse.macos.app"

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
        return lines.map(foldICSLine).joined(separator: "\r\n") + "\r\n"
    }

    /// 按 RFC 5545 Section 3.1 对超过 75 UTF-8 字节的属性行在完整字符边界处折行（避免切断中文多字节字符）
    public static func foldICSLine(_ line: String) -> String {
        guard line.utf8.count > 75 else { return line }
        var segments: [String] = []
        var current = ""
        var currentBytes = 0
        var maxOctets = 75 // Subsequent folded lines start with 1 space byte, leaving 74 content octets

        for ch in line {
            let chBytes = String(ch).utf8.count
            if currentBytes + chBytes > maxOctets && !current.isEmpty {
                segments.append(current)
                current = String(ch)
                currentBytes = chBytes
                maxOctets = 74
            } else {
                current.append(ch)
                currentBytes += chBytes
            }
        }
        if !current.isEmpty {
            segments.append(current)
        }
        return segments.joined(separator: "\r\n ")
    }

    /// 原生写入 macOS Apple Calendar（自动检测默认可写日历并对同标题同时间事件幂等去重）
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
        guard let calendar = store.defaultCalendarForNewEvents else {
            throw CalendarExportError.noWritableCalendar
        }

        let yearSuffix = item.yearLabel.map { " \($0)" } ?? ""
        let expectedTitle = "[\(item.rank.badgeText)] \(item.abbr)\(yearSuffix) · \(item.milestoneKind.label)"
        let startDate = targetDate.addingTimeInterval(-3600)

        // Check existing event in Full-Access mode if readable to prevent duplicates
        let predicate = store.predicateForEvents(
            withStart: startDate.addingTimeInterval(-60),
            end: targetDate.addingTimeInterval(60),
            calendars: [calendar]
        )
        let existing = store.events(matching: predicate).first { $0.title == expectedTitle }

        let event = existing ?? EKEvent(eventStore: store)
        event.title = expectedTitle
        event.startDate = startDate
        event.endDate = targetDate
        event.calendar = calendar
        if let place = item.place, !place.isEmpty {
            event.location = place
        }
        if let url = URL(string: item.cfpLink ?? item.link) {
            event.url = url
        }
        event.notes = "\(item.fullName)\n领域：\(item.domain.fullName)\n时区：\(item.rawTimezone ?? "AoE")"
        event.alarms = [
            EKAlarm(relativeOffset: -7 * 86400),
            EKAlarm(relativeOffset: -1 * 86400),
            EKAlarm(relativeOffset: -3 * 3600)
        ]

        try store.save(event, span: .thisEvent)
        return existing != nil
            ? "已更新 macOS 日历提醒：\(item.abbr)\(yearSuffix)"
            : "已同步至 macOS 日历：\(item.abbr)\(yearSuffix)"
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
