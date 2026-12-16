import Foundation

// MARK: - Academic Pulse Calendar Models & Month Grid Engine (Watched Venues + Personal Submissions)

public enum CalendarScopeFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case all = "all"
    case watchedVenues = "watched"
    case personalSubmissions = "personal"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "全部脉搏"
        case .watchedVenues: return "关注会议"
        case .personalSubmissions: return "我的投稿"
        }
    }
}

public enum CalendarEntryKind: String, Codable, Equatable, Sendable {
    case watchedAbstract
    case watchedPaper
    case watchedRebuttal
    case watchedDecision
    case watchedSpecialIssue
    case personalHistoryMilestone
    case personalAcceptedMilestone
    case personalUpcomingDeadline

    public var isPersonal: Bool {
        switch self {
        case .personalHistoryMilestone, .personalAcceptedMilestone, .personalUpcomingDeadline:
            return true
        case .watchedAbstract, .watchedPaper, .watchedRebuttal, .watchedDecision, .watchedSpecialIssue:
            return false
        }
    }
}

public struct CalendarDayKey: Hashable, Comparable, Codable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(date: Date, timeZone: TimeZone = .current) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        self.year = comps.year ?? 2026
        self.month = comps.month ?? 1
        self.day = comps.day ?? 1
    }

    public static func < (lhs: CalendarDayKey, rhs: CalendarDayKey) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        if lhs.month != rhs.month { return lhs.month < rhs.month }
        return lhs.day < rhs.day
    }

    public func toDate(hour: Int = 12, minute: Int = 0, timeZone: TimeZone = .current) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let comps = DateComponents(timeZone: timeZone, year: year, month: month, day: day, hour: hour, minute: minute, second: 0)
        return cal.date(from: comps) ?? Date()
    }

    public var monthTitle: String {
        "\(year) 年 \(month) 月"
    }

    public var shortDateLabel: String {
        String(format: "%02d月%02d日", month, day)
    }
}

public struct CalendarEventEntry: Identifiable, Equatable, Sendable {
    public let id: String
    public let dayKey: CalendarDayKey
    public let timestamp: Date
    public let kind: CalendarEntryKind
    public let venueAbbr: String
    public let title: String
    public let badgeLabel: String
    public let rank: CCFRank
    public let domain: CCFDomain
    public let linkedDisplayItemID: String?
    public let isUrgent: Bool
    public let isPast: Bool
    public let isPreviewFallback: Bool

    public init(
        id: String,
        dayKey: CalendarDayKey,
        timestamp: Date,
        kind: CalendarEntryKind,
        venueAbbr: String,
        title: String,
        badgeLabel: String,
        rank: CCFRank,
        domain: CCFDomain,
        linkedDisplayItemID: String?,
        isUrgent: Bool,
        isPast: Bool,
        isPreviewFallback: Bool = false
    ) {
        self.id = id
        self.dayKey = dayKey
        self.timestamp = timestamp
        self.kind = kind
        self.venueAbbr = venueAbbr
        self.title = title
        self.badgeLabel = badgeLabel
        self.rank = rank
        self.domain = domain
        self.linkedDisplayItemID = linkedDisplayItemID
        self.isUrgent = isUrgent
        self.isPast = isPast
        self.isPreviewFallback = isPreviewFallback
    }
}

public struct CalendarGridCell: Identifiable, Equatable, Sendable {
    public var id: String { "\(dayKey.year)-\(dayKey.month)-\(dayKey.day)" }
    public let dayKey: CalendarDayKey
    public let isCurrentMonth: Bool
    public let isToday: Bool
    public let isWeekend: Bool
    public let entries: [CalendarEventEntry]

    public var hasWatchedEntries: Bool {
        entries.contains { !$0.kind.isPersonal }
    }

    public var hasPersonalEntries: Bool {
        entries.contains { $0.kind.isPersonal }
    }

    public var hasAcceptedCelebration: Bool {
        entries.contains { $0.kind == .personalAcceptedMilestone }
    }

    public var hasUrgentDeadline: Bool {
        entries.contains { $0.isUrgent && !$0.isPast }
    }
}

public struct CalendarViewSnapshot: Equatable, Sendable {
    public let year: Int
    public let month: Int
    public let selectedDay: CalendarDayKey
    public let cells: [CalendarGridCell]
    public let allEntries: [CalendarEventEntry]
    public let monthEntries: [CalendarEventEntry]
    public let selectedDayEntries: [CalendarEventEntry]
    public let watchedMonthCount: Int
    public let personalMonthCount: Int
    public let usingPreviewFallback: Bool

    public var monthTitle: String {
        "\(year) 年 \(month) 月"
    }
}

public enum AcademicCalendarEngine {
    public static let weekdayHeaders: [String] = ["一", "二", "三", "四", "五", "六", "日"]

    public static func stepMonth(year: Int, month: Int, delta: Int) -> (year: Int, month: Int) {
        let total = (year * 12 + (month - 1)) + delta
        var newYear = total / 12
        var newMonth = (total % 12) + 1
        if newMonth <= 0 {
            newMonth += 12
            newYear -= 1
        }
        return (newYear, newMonth)
    }

    /// 汇总已关注会议的全生命周期阶段（摘要/全文/Rebuttal/放榜）、已关注期刊特刊，以及个人科研工作的全部历史投稿节点与未来待办截止日
    public static func buildEntries(
        scope: CalendarScopeFilter,
        watchedVenueKeys: Set<String>,
        conferences: [TrackedDisplayItem],
        notifications: [TrackedDisplayItem],
        specialIssues: [TrackedDisplayItem],
        fallbackOverviewItems: [TrackedDisplayItem],
        researchWorks: [ResearchWorkProject],
        now: Date,
        timeZone: TimeZone = .current
    ) -> (entries: [CalendarEventEntry], usingPreviewFallback: Bool) {
        var results: [CalendarEventEntry] = []
        var usedFallback = false

        // 1. Watched Conferences & Special Issues
        if scope == .all || scope == .watchedVenues {
            var seenStageKeys = Set<String>()
            let watchedConfs = (conferences + notifications).filter { watchedVenueKeys.contains($0.watchKey) }
            let watchedSIs = specialIssues.filter {
                watchedVenueKeys.contains($0.watchKey) || watchedVenueKeys.contains("journal:\($0.abbr)")
            }

            let confSource: [TrackedDisplayItem]
            if watchedConfs.isEmpty && watchedSIs.isEmpty && watchedVenueKeys.isEmpty {
                confSource = fallbackOverviewItems.filter { $0.category != .personalRevision }
                usedFallback = !confSource.isEmpty
            } else {
                confSource = watchedConfs
            }

            for item in confSource {
                if !item.stages.isEmpty {
                    for st in item.stages {
                        guard let stDate = st.date else { continue }
                        let epoch = Int64(stDate.timeIntervalSince1970)
                        let dedupKey = "\(item.watchKey)|\(st.kind.rawValue)|\(epoch)"
                        guard seenStageKeys.insert(dedupKey).inserted else { continue }

                        let entryKind: CalendarEntryKind = {
                            switch st.kind {
                            case .abstractDeadline: return .watchedAbstract
                            case .paperDeadline: return .watchedPaper
                            case .rebuttalDeadline: return .watchedRebuttal
                            case .decisionNotification: return .watchedDecision
                            default: return .watchedPaper
                            }
                        }()

                        let roundSuffix = item.roundComment.map { $0.isEmpty ? "" : " (\($0))" } ?? ""
                        let yr = item.yearLabel.map { " \($0)" } ?? ""
                        let isPast = stDate <= now
                        let isUrgent = !isPast && stDate.timeIntervalSince(now) <= 7 * 86400

                        results.append(
                            CalendarEventEntry(
                                id: "cal-conf-\(dedupKey)",
                                dayKey: CalendarDayKey(date: stDate, timeZone: timeZone),
                                timestamp: stDate,
                                kind: entryKind,
                                venueAbbr: "\(item.abbr)\(yr)",
                                title: "\(item.fullName)\(roundSuffix)",
                                badgeLabel: st.kind.label,
                                rank: item.rank,
                                domain: item.domain,
                                linkedDisplayItemID: item.id,
                                isUrgent: isUrgent,
                                isPast: isPast,
                                isPreviewFallback: usedFallback
                            )
                        )
                    }
                } else if let ddl = item.targetDate {
                    let epoch = Int64(ddl.timeIntervalSince1970)
                    let dedupKey = "\(item.watchKey)|\(item.milestoneKind.rawValue)|\(epoch)"
                    guard seenStageKeys.insert(dedupKey).inserted else { continue }
                    let isPast = ddl <= now
                    let isUrgent = !isPast && ddl.timeIntervalSince(now) <= 7 * 86400
                    results.append(
                        CalendarEventEntry(
                            id: "cal-item-\(dedupKey)",
                            dayKey: CalendarDayKey(date: ddl, timeZone: timeZone),
                            timestamp: ddl,
                            kind: item.category == .specialIssueAndJF ? .watchedSpecialIssue : .watchedPaper,
                            venueAbbr: item.abbr,
                            title: item.fullName,
                            badgeLabel: item.milestoneKind.label,
                            rank: item.rank,
                            domain: item.domain,
                            linkedDisplayItemID: item.id,
                            isUrgent: isUrgent,
                            isPast: isPast,
                            isPreviewFallback: usedFallback
                        )
                    )
                }
            }

            for si in watchedSIs {
                guard let ddl = si.targetDate else { continue }
                let epoch = Int64(ddl.timeIntervalSince1970)
                let dedupKey = "\(si.watchKey)|si|\(epoch)"
                guard seenStageKeys.insert(dedupKey).inserted else { continue }
                let isPast = ddl <= now
                let isUrgent = !isPast && ddl.timeIntervalSince(now) <= 7 * 86400
                results.append(
                    CalendarEventEntry(
                        id: "cal-si-\(si.id)",
                        dayKey: CalendarDayKey(date: ddl, timeZone: timeZone),
                        timestamp: ddl,
                        kind: .watchedSpecialIssue,
                        venueAbbr: si.abbr,
                        title: si.fullName,
                        badgeLabel: si.milestoneKind.label,
                        rank: si.rank,
                        domain: si.domain,
                        linkedDisplayItemID: si.id,
                        isUrgent: isUrgent,
                        isPast: isPast,
                        isPreviewFallback: false
                    )
                )
            }
        }

        // 2. Personal Research Work Submission History Milestones & Upcoming Deadlines
        if scope == .all || scope == .personalSubmissions {
            for work in researchWorks {
                let workItemID = "work-\(work.id)"

                // 2a. Every recorded historical submission/rebuttal/revision/acceptance milestone
                for ev in work.chronologicalEvents {
                    let kind: CalendarEntryKind = (ev.kind == .accepted)
                        ? .personalAcceptedMilestone
                        : .personalHistoryMilestone
                    let detailNote = ev.note.isEmpty ? work.title : "\(work.title) · \(ev.note)"
                    results.append(
                        CalendarEventEntry(
                            id: "cal-work-ev-\(work.id)-\(ev.id)",
                            dayKey: CalendarDayKey(date: ev.timestamp, timeZone: timeZone),
                            timestamp: ev.timestamp,
                            kind: kind,
                            venueAbbr: ev.venueAbbr,
                            title: detailNote,
                            badgeLabel: ev.kind == .accepted ? "🎉 论文录用" : ev.kind.label,
                            rank: ev.rank,
                            domain: work.domain,
                            linkedDisplayItemID: workItemID,
                            isUrgent: false,
                            isPast: ev.timestamp <= now,
                            isPreviewFallback: false
                        )
                    )
                }

                // 2b. Upcoming target submission / revision / camera-ready deadline for active works
                if !work.isArchived, let nextDDL = work.nextDeadline {
                    let isPast = nextDDL <= now
                    let isUrgent = !isPast && nextDDL.timeIntervalSince(now) <= 7 * 86400
                    results.append(
                        CalendarEventEntry(
                            id: "cal-work-ddl-\(work.id)",
                            dayKey: CalendarDayKey(date: nextDDL, timeZone: timeZone),
                            timestamp: nextDDL,
                            kind: .personalUpcomingDeadline,
                            venueAbbr: work.currentVenueAbbr,
                            title: work.title,
                            badgeLabel: "\(work.currentStatusText)截止",
                            rank: work.currentRank,
                            domain: work.domain,
                            linkedDisplayItemID: workItemID,
                            isUrgent: isUrgent,
                            isPast: isPast,
                            isPreviewFallback: false
                        )
                    )
                }
            }
        }

        results.sort { a, b in
            if a.timestamp != b.timestamp { return a.timestamp < b.timestamp }
            return a.id < b.id
        }
        return (results, usedFallback)
    }

    /// 构建标准 6 行 × 7 列（周一至周日，共 42 格）的月历网格
    public static func buildMonthGrid(
        year: Int,
        month: Int,
        entries: [CalendarEventEntry],
        now: Date,
        timeZone: TimeZone = .current
    ) -> [CalendarGridCell] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        cal.firstWeekday = 2 // Monday = 2 in Gregorian Calendar

        let todayKey = CalendarDayKey(date: now, timeZone: timeZone)
        var byDay: [CalendarDayKey: [CalendarEventEntry]] = [:]
        for entry in entries {
            byDay[entry.dayKey, default: []].append(entry)
        }

        let firstComps = DateComponents(timeZone: timeZone, year: year, month: month, day: 1, hour: 12)
        guard let firstOfMonth = cal.date(from: firstComps),
              let dayRange = cal.range(of: .day, in: .month, for: firstOfMonth) else {
            return []
        }

        // Gregorian weekday: 1 = Sunday, 2 = Monday ... 7 = Saturday -> convert to Monday-based 0...6
        let gregWeekday = cal.component(.weekday, from: firstOfMonth)
        let leadingCount = (gregWeekday + 5) % 7
        let daysInMonth = dayRange.count

        let prevYM = stepMonth(year: year, month: month, delta: -1)
        let prevFirstComps = DateComponents(timeZone: timeZone, year: prevYM.year, month: prevYM.month, day: 1, hour: 12)
        let prevMonthDays: Int = {
            if let d = cal.date(from: prevFirstComps), let r = cal.range(of: .day, in: .month, for: d) {
                return r.count
            }
            return 30
        }()

        let nextYM = stepMonth(year: year, month: month, delta: 1)

        var cells: [CalendarGridCell] = []
        cells.reserveCapacity(42)

        // 1. Leading days from previous month
        if leadingCount > 0 {
            for i in 0..<leadingCount {
                let d = prevMonthDays - leadingCount + 1 + i
                let key = CalendarDayKey(year: prevYM.year, month: prevYM.month, day: d)
                let col = cells.count % 7
                cells.append(
                    CalendarGridCell(
                        dayKey: key,
                        isCurrentMonth: false,
                        isToday: key == todayKey,
                        isWeekend: col >= 5,
                        entries: byDay[key] ?? []
                    )
                )
            }
        }

        // 2. Current month days
        for d in 1...daysInMonth {
            let key = CalendarDayKey(year: year, month: month, day: d)
            let col = cells.count % 7
            cells.append(
                CalendarGridCell(
                    dayKey: key,
                    isCurrentMonth: true,
                    isToday: key == todayKey,
                    isWeekend: col >= 5,
                    entries: byDay[key] ?? []
                )
            )
        }

        // 3. Trailing days from next month up to 42 cells
        var nextDay = 1
        while cells.count < 42 {
            let key = CalendarDayKey(year: nextYM.year, month: nextYM.month, day: nextDay)
            let col = cells.count % 7
            cells.append(
                CalendarGridCell(
                    dayKey: key,
                    isCurrentMonth: false,
                    isToday: key == todayKey,
                    isWeekend: col >= 5,
                    entries: byDay[key] ?? []
                )
            )
            nextDay += 1
        }

        return cells
    }

    public static func nearestFocusEntry(
        in entries: [CalendarEventEntry],
        now: Date
    ) -> CalendarEventEntry? {
        if let nextUpcoming = entries.first(where: { $0.timestamp >= now }) {
            return nextUpcoming
        }
        return entries.last
    }

    public static func buildSnapshot(
        year: Int,
        month: Int,
        selectedDay: CalendarDayKey,
        scope: CalendarScopeFilter,
        watchedVenueKeys: Set<String>,
        conferences: [TrackedDisplayItem],
        notifications: [TrackedDisplayItem],
        specialIssues: [TrackedDisplayItem],
        fallbackOverviewItems: [TrackedDisplayItem],
        researchWorks: [ResearchWorkProject],
        now: Date,
        timeZone: TimeZone = .current
    ) -> CalendarViewSnapshot {
        let (allEntries, usingFallback) = buildEntries(
            scope: scope,
            watchedVenueKeys: watchedVenueKeys,
            conferences: conferences,
            notifications: notifications,
            specialIssues: specialIssues,
            fallbackOverviewItems: fallbackOverviewItems,
            researchWorks: researchWorks,
            now: now,
            timeZone: timeZone
        )
        let cells = buildMonthGrid(
            year: year,
            month: month,
            entries: allEntries,
            now: now,
            timeZone: timeZone
        )
        let monthEntries = allEntries.filter { $0.dayKey.year == year && $0.dayKey.month == month }
        let selectedEntries = allEntries.filter { $0.dayKey == selectedDay }
        let watchedCount = monthEntries.filter { !$0.kind.isPersonal }.count
        let personalCount = monthEntries.filter { $0.kind.isPersonal }.count

        return CalendarViewSnapshot(
            year: year,
            month: month,
            selectedDay: selectedDay,
            cells: cells,
            allEntries: allEntries,
            monthEntries: monthEntries,
            selectedDayEntries: selectedEntries,
            watchedMonthCount: watchedCount,
            personalMonthCount: personalCount,
            usingPreviewFallback: usingFallback
        )
    }
}
