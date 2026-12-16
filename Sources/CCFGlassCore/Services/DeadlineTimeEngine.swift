import Foundation

public enum DeadlineTimeEngine {

    /// 解析 CCFDDL 时区标识（支持 AoE = UTC-12, UTC, UTC+8, UTC-5 等）
    public static func parseTimeZone(_ raw: String?) -> TimeZone {
        guard let cleaned = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !cleaned.isEmpty else {
            return TimeZone(secondsFromGMT: -12 * 3600)!
        }
        if cleaned.caseInsensitiveCompare("AoE") == .orderedSame {
            return TimeZone(secondsFromGMT: -12 * 3600)!
        }
        let upper = cleaned.uppercased()
        if upper == "UTC" || upper == "GMT" {
            return TimeZone(secondsFromGMT: 0)!
        }
        if upper.hasPrefix("UTC") || upper.hasPrefix("GMT") {
            let offsetStr = String(upper.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            if let hours = Double(offsetStr) {
                let secs = Int((hours * 3600.0).rounded())
                if let tz = TimeZone(secondsFromGMT: secs) {
                    return tz
                }
            }
            // Handle UTC+08:00 style
            let parts = offsetStr.split(separator: ":")
            if parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) {
                let sign = h < 0 || offsetStr.hasPrefix("-") ? -1 : 1
                let secs = sign * (abs(h) * 3600 + m * 60)
                if let tz = TimeZone(secondsFromGMT: secs) {
                    return tz
                }
            }
        }
        return TimeZone(identifier: cleaned) ?? TimeZone(secondsFromGMT: -12 * 3600)!
    }

    /// 将会议原始时间字符串（例如 "2027-01-11 23:59:59" 或 "2027-01-11"）按会议时区转换为绝对 Date
    public static func parseDeadlineDate(_ raw: String?, timezone: String?) -> Date? {
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty,
              text.uppercased() != "TBD" else {
            return nil
        }
        let tz = parseTimeZone(timezone)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz

        let normalized = text.count == 10 ? "\(text) 23:59:59" : text
        let parts = normalized.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let dParts = parts[0].split(separator: "-")
        let tParts = parts[1].split(separator: ":")
        guard dParts.count == 3, tParts.count >= 2,
              let year = Int(dParts[0]),
              let month = Int(dParts[1]),
              let day = Int(dParts[2]),
              let hour = Int(tParts[0]),
              let minute = Int(tParts[1]) else {
            return nil
        }
        let second = tParts.count >= 3 ? (Int(tParts[2]) ?? 59) : 59

        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = second
        comps.timeZone = tz
        return cal.date(from: comps)
    }

    /// 转换为可读的本地截止时间字符串（例如 "2027-01-12 19:59"）
    public static func formatLocalDeadline(_ date: Date, localTimeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = localTimeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    /// 紧凑型侧边栏倒计时文案（如 "2天19时", "25天", "14时32分"）
    public static func formatCompactCountdown(to target: Date, from now: Date = Date()) -> String {
        let diff = Int(target.timeIntervalSince(now))
        if diff <= 0 { return "已截止" }
        let days = diff / 86400
        let hours = (diff % 86400) / 3600
        let mins = (diff % 3600) / 60

        if days >= 30 {
            return "\(days)天"
        } else if days >= 1 {
            return "\(days)天\(String(format: "%02d", hours))时"
        } else if hours >= 1 {
            return "\(hours)时\(String(format: "%02d", mins))分"
        } else {
            return "\(max(1, mins))分钟"
        }
    }

    /// 详情浮出卡大号主指标文案（如 ("25", "天 19 小时") 或 ("18", "小时 42 分")）
    public static func formatHeroCountdown(to target: Date, from now: Date = Date()) -> (primary: String, unit: String) {
        let diff = Int(target.timeIntervalSince(now))
        if diff <= 0 { return ("已截止", "") }
        let days = diff / 86400
        let hours = (diff % 86400) / 3600
        let mins = (diff % 3600) / 60

        if days >= 1 {
            return ("\(days)", "天 \(String(format: "%02d", hours)) 小时")
        } else if hours >= 1 {
            return ("\(hours)", "小时 \(String(format: "%02d", mins)) 分")
        } else {
            return ("\(max(1, mins))", "分钟")
        }
    }

    /// 是否处于紧急区间（小于 7 天）
    public static func isUrgent(_ target: Date?, from now: Date = Date()) -> Bool {
        guard let target else { return false }
        let remaining = target.timeIntervalSince(now)
        return remaining > 0 && remaining <= 7 * 86400
    }

    /// 是否处于「硬摘要锁 (Hard Abstract Lock)」高危提醒窗口（会议要求先交摘要，且距离摘要截止不足 96 小时）
    public static func hasHardAbstractLockWarning(_ item: TrackedDisplayItem, from now: Date = Date()) -> Bool {
        guard let absStage = item.stages.first(where: { $0.kind == .abstractDeadline }),
              let absDate = absStage.date,
              item.stages.contains(where: { $0.kind == .paperDeadline }) else {
            return false
        }
        let rem = absDate.timeIntervalSince(now)
        return rem > 0 && rem <= 96 * 3600
    }

    /// 冲刺舱秒级倒计时格式（如 "26d 19:42:08" 或 "47:18:05"）
    public static func formatSprintPrecisionCountdown(to target: Date, from now: Date = Date()) -> String {
        let diff = max(0, Int(target.timeIntervalSince(now)))
        let days = diff / 86400
        let hours = (diff % 86400) / 3600
        let mins = (diff % 3600) / 60
        let secs = diff % 60
        if days > 0 {
            return String(format: "%dd %02d:%02d:%02d", days, hours, mins, secs)
        }
        return String(format: "%02d:%02d:%02d", hours, mins, secs)
    }

    /// 收起态窄胶囊微缩环形表盘进度（以 30 天为满环基准，越临近越满，返回 0.08 ... 1.0）
    public static func ambientRingProgress(to target: Date, from now: Date = Date()) -> (progress: Double, microText: String) {
        let rem = target.timeIntervalSince(now)
        if rem <= 0 { return (1.0, "0h") }
        let windowSpan: TimeInterval = 30 * 86400
        let prog = min(1.0, max(0.10, 1.0 - (rem / windowSpan)))
        let days = Int(rem) / 86400
        let hours = Int(rem) / 3600
        let text = days >= 1 ? "\(days)d" : "\(max(1, hours))h"
        return (prog, text)
    }

    /// 将全部原始会议列表解析为「投稿截稿监控项」与「Rebuttal / 录用放榜通知监控项」
    public static func resolveConferenceItems(
        venues: [RawConferenceVenue],
        acceptanceMap: [String: [AcceptanceYearPoint]],
        now: Date = Date()
    ) -> (submissions: [TrackedDisplayItem], notifications: [TrackedDisplayItem]) {
        var submissions: [TrackedDisplayItem] = []
        var notifications: [TrackedDisplayItem] = []

        for venue in venues {
            guard let domain = CCFDomain(rawValue: venue.sub) else { continue }
            let rank = CCFRank(rawValue: venue.rank.ccf ?? "N") ?? .N
            guard rank != .N else { continue }

            let accHistory = acceptanceMap[venue.title.uppercased()] ?? []
            let sortedConfs = venue.confs.sorted { $0.year < $1.year }
            // Check recent 3 editions so multi-year overlaps (e.g. 2027 notification + 2027/2028 round) are captured
            let candidateConfs = sortedConfs.suffix(3)

            var bestSubmission: TrackedDisplayItem?
            var bestNotification: TrackedDisplayItem?

            for edition in candidateConfs {
                guard let timelines = edition.timeline, !timelines.isEmpty else { continue }
                let tz = edition.timezone

                for (idx, node) in timelines.enumerated() {
                    let absDate = parseDeadlineDate(node.abstract_deadline, timezone: tz)
                    let paperDate = parseDeadlineDate(node.deadline, timezone: tz)
                    let rebDate = parseDeadlineDate(node.rebuttal_deadline, timezone: tz)
                    let decDate = parseDeadlineDate(node.decision_deadline, timezone: tz)

                    // 1. Check upcoming submission milestone (Abstract or Full Paper)
                    let activeSubKind: MilestoneKind?
                    let activeSubDate: Date?
                    if let absDate, absDate > now, let paperDate, paperDate > now {
                        // Show abstract deadline first if within 14 days or before abstract closes, while full timeline shows both
                        if absDate.timeIntervalSince(now) <= 21 * 86400 {
                            activeSubKind = .abstractDeadline
                            activeSubDate = absDate
                        } else {
                            activeSubKind = .paperDeadline
                            activeSubDate = paperDate
                        }
                    } else if let paperDate, paperDate > now {
                        activeSubKind = .paperDeadline
                        activeSubDate = paperDate
                    } else if let absDate, absDate > now {
                        activeSubKind = .abstractDeadline
                        activeSubDate = absDate
                    } else {
                        activeSubKind = nil
                        activeSubDate = nil
                    }

                    if let kind = activeSubKind, let subDate = activeSubDate {
                        let stages = buildStages(
                            absDate: absDate,
                            paperDate: paperDate,
                            rebDate: rebDate,
                            decDate: decDate,
                            activeKind: kind,
                            now: now
                        )
                        let item = TrackedDisplayItem(
                            id: "conf-sub-\(venue.sub)-\(edition.id)-\(idx)",
                            watchKey: "conf:\(venue.sub):\(venue.title)",
                            category: .conferenceSubmission,
                            abbr: venue.title,
                            fullName: venue.description ?? venue.title,
                            yearLabel: "\(edition.year)",
                            domain: domain,
                            rank: rank,
                            coreRank: nonN(venue.rank.core),
                            thcplRank: nonN(venue.rank.thcpl),
                            milestoneKind: kind,
                            roundComment: node.comment,
                            targetDate: subDate,
                            rawTimezone: tz ?? "AoE",
                            place: edition.place,
                            dateRangeText: edition.date,
                            link: edition.link ?? "https://ccfddl.com/",
                            cfpLink: edition.link,
                            publisher: nil,
                            journalFirstNote: nil,
                            cycleNote: nil,
                            isExtended: (node.comment?.localizedCaseInsensitiveContains("extend") ?? false),
                            stages: stages,
                            acceptanceHistory: accHistory,
                            openSpecialIssues: [],
                            revisionTask: nil
                        )
                        if let currentBest = bestSubmission, let currentTarget = currentBest.targetDate {
                            if subDate < currentTarget {
                                bestSubmission = item
                            }
                        } else {
                            bestSubmission = item
                        }
                    }

                    // 2. Check Post-Submission Notification / Rebuttal milestone (when paper deadline has passed or rebuttal/decision is upcoming)
                    let paperPassed = (paperDate == nil) || (paperDate! <= now)
                    let activeNotifKind: MilestoneKind?
                    let activeNotifDate: Date?
                    if let rebDate, rebDate > now, paperPassed {
                        activeNotifKind = .rebuttalDeadline
                        activeNotifDate = rebDate
                    } else if let decDate, decDate > now, paperPassed {
                        activeNotifKind = .decisionNotification
                        activeNotifDate = decDate
                    } else {
                        activeNotifKind = nil
                        activeNotifDate = nil
                    }

                    if let nKind = activeNotifKind, let nDate = activeNotifDate {
                        let stages = buildStages(
                            absDate: absDate,
                            paperDate: paperDate,
                            rebDate: rebDate,
                            decDate: decDate,
                            activeKind: nKind,
                            now: now
                        )
                        let item = TrackedDisplayItem(
                            id: "conf-notif-\(venue.sub)-\(edition.id)-\(idx)",
                            watchKey: "conf:\(venue.sub):\(venue.title)",
                            category: .notificationAndRebuttal,
                            abbr: venue.title,
                            fullName: venue.description ?? venue.title,
                            yearLabel: "\(edition.year)",
                            domain: domain,
                            rank: rank,
                            coreRank: nonN(venue.rank.core),
                            thcplRank: nonN(venue.rank.thcpl),
                            milestoneKind: nKind,
                            roundComment: node.comment,
                            targetDate: nDate,
                            rawTimezone: tz ?? "AoE",
                            place: edition.place,
                            dateRangeText: edition.date,
                            link: edition.link ?? "https://ccfddl.com/",
                            cfpLink: edition.link,
                            publisher: nil,
                            journalFirstNote: nil,
                            cycleNote: nil,
                            isExtended: false,
                            stages: stages,
                            acceptanceHistory: accHistory,
                            openSpecialIssues: [],
                            revisionTask: nil
                        )
                        if let currentBest = bestNotification, let currentTarget = currentBest.targetDate {
                            if nDate < currentTarget {
                                bestNotification = item
                            }
                        } else {
                            bestNotification = item
                        }
                    }
                }
            }

            if let bestSubmission {
                submissions.append(bestSubmission)
            }
            if let bestNotification {
                notifications.append(bestNotification)
            }
        }

        submissions.sort { ($0.targetDate ?? .distantFuture) < ($1.targetDate ?? .distantFuture) }
        notifications.sort { ($0.targetDate ?? .distantFuture) < ($1.targetDate ?? .distantFuture) }
        return (submissions, notifications)
    }

    private static func nonN(_ val: String?) -> String? {
        guard let val, !val.isEmpty, val != "N" else { return nil }
        return val
    }

    private static func buildStages(
        absDate: Date?,
        paperDate: Date?,
        rebDate: Date?,
        decDate: Date?,
        activeKind: MilestoneKind,
        now: Date
    ) -> [LifecycleStagePoint] {
        var result: [LifecycleStagePoint] = []
        if let absDate {
            result.append(LifecycleStagePoint(
                kind: .abstractDeadline,
                label: "摘要",
                date: absDate,
                isCompleted: absDate <= now,
                isCurrent: activeKind == .abstractDeadline
            ))
        }
        if let paperDate {
            result.append(LifecycleStagePoint(
                kind: .paperDeadline,
                label: "全文",
                date: paperDate,
                isCompleted: paperDate <= now,
                isCurrent: activeKind == .paperDeadline
            ))
        }
        if let rebDate {
            result.append(LifecycleStagePoint(
                kind: .rebuttalDeadline,
                label: "Rebuttal",
                date: rebDate,
                isCompleted: rebDate <= now,
                isCurrent: activeKind == .rebuttalDeadline
            ))
        }
        if let decDate {
            result.append(LifecycleStagePoint(
                kind: .decisionNotification,
                label: "放榜",
                date: decDate,
                isCompleted: decDate <= now,
                isCurrent: activeKind == .decisionNotification
            ))
        }
        return result
    }
}
