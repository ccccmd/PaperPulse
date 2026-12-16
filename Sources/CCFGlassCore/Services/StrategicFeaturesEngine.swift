import Foundation
import PDFKit

// MARK: - Active Paper Sprint / Crunch HUD Models

public struct SprintChecklistItem: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var isDone: Bool

    public init(id: String, title: String, isDone: Bool = false) {
        self.id = id
        self.title = title
        self.isDone = isDone
    }

    public static var defaultConferenceChecklist: [SprintChecklistItem] {
        [
            SprintChecklistItem(id: "abs", title: "Abstract 摘要占坑与作者顺序锁定"),
            SprintChecklistItem(id: "anon", title: "双盲匿名自检（Git 仓库 / 致谢 / PDF 元数据）"),
            SprintChecklistItem(id: "page", title: "正文与参考文献页数合规核对"),
            SprintChecklistItem(id: "art", title: "开源 Artifact / 匿名复现包链接有效性"),
            SprintChecklistItem(id: "upload", title: "HotCRP / EasyChair 终版 PDF 字体嵌入确认")
        ]
    }
}

public struct ActiveSprintConfig: Codable, Equatable, Sendable {
    public var targetWatchKey: String
    public var targetDisplayTitle: String
    public var checklist: [SprintChecklistItem]
    public var linkedPDFPath: String?
    public var pageLimit: Int

    public init(
        targetWatchKey: String,
        targetDisplayTitle: String,
        checklist: [SprintChecklistItem] = SprintChecklistItem.defaultConferenceChecklist,
        linkedPDFPath: String? = nil,
        pageLimit: Int = 10
    ) {
        self.targetWatchKey = targetWatchKey
        self.targetDisplayTitle = targetDisplayTitle
        self.checklist = checklist
        self.linkedPDFPath = linkedPDFPath
        self.pageLimit = pageLimit
    }

    public var completedCount: Int {
        checklist.filter(\.isDone).count
    }
}

public struct LocalPDFPageStatus: Equatable, Sendable {
    public let fileName: String
    public let currentPageCount: Int
    public let pageLimit: Int
    public let lastModified: Date?

    public var isOverLimit: Bool {
        currentPageCount > pageLimit
    }

    public var summaryText: String {
        if isOverLimit {
            return "\(currentPageCount)/\(pageLimit)页 · 超\(currentPageCount - pageLimit)页"
        }
        return "\(currentPageCount)/\(pageLimit)页 · 合规"
    }
}

public enum LocalPDFPageInspector {
    public static func inspect(pdfPath: String?, pageLimit: Int) -> LocalPDFPageStatus? {
        guard let pdfPath, !pdfPath.isEmpty else { return nil }
        let url = URL(fileURLWithPath: pdfPath)
        guard FileManager.default.fileExists(atPath: url.path),
              let doc = PDFDocument(url: url) else {
            return nil
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let mtime = attrs?[.modificationDate] as? Date
        return LocalPDFPageStatus(
            fileName: url.lastPathComponent,
            currentPageCount: doc.pageCount,
            pageLimit: max(1, pageLimit),
            lastModified: mtime
        )
    }
}

// MARK: - Plan B Resubmission Relay Engine ("被拒无缝转投接力链")

public struct RelayRecommendation: Identifiable, Equatable, Sendable {
    public let id: String
    public let targetItemID: String
    public let abbr: String
    public let rank: CCFRank
    public let milestoneLabel: String
    public let gapDaysAfterDecision: Int? // nil for instant rolling top journal
    public let targetDate: Date?

    public var gapTagText: String {
        if let days = gapDaysAfterDecision {
            return "放榜后 +\(days)天"
        }
        return "随时无缝转投"
    }
}

public enum ResubmissionRelayEngine {
    /// 基于当前会议的放榜日（Decision Date，若暂无则以截稿日+75天推算），推荐放榜后 10~85 天黄金改稿窗内的同领域接力目标
    public static func recommendRelayTargets(
        for source: TrackedDisplayItem,
        conferencePool: [TrackedDisplayItem],
        specialIssuePool: [TrackedDisplayItem],
        journalPool: [TrackedDisplayItem]
    ) -> (anchorLabel: String, relays: [RelayRecommendation]) {
        guard source.category == .conferenceSubmission || source.category == .notificationAndRebuttal else {
            return ("", [])
        }

        // Find decision notification date from 4-stage track, or fallback
        let decisionStageDate = source.stages.first(where: { $0.kind == .decisionNotification })?.date
        let anchorDate: Date
        let anchorDesc: String
        if let dec = decisionStageDate {
            anchorDate = dec
            let f = DateFormatter()
            f.dateFormat = "MM/dd"
            anchorDesc = "\(source.abbr) \(f.string(from: dec)) 放榜后接力"
        } else if let subDate = source.targetDate {
            anchorDate = subDate.addingTimeInterval(75 * 86400)
            anchorDesc = "预估审稿周期后接力"
        } else {
            return ("", [])
        }

        var candidates: [RelayRecommendation] = []
        let minBuffer: TimeInterval = 8 * 86400    // 至少留 8 天吸收审稿意见改稿
        let maxBuffer: TimeInterval = 110 * 86400  // 3.5 个月内不浪费空窗期

        for cand in (conferencePool + specialIssuePool) {
            guard cand.domain == source.domain,
                  cand.watchKey != source.watchKey,
                  let ddl = cand.targetDate else {
                continue
            }
            let gap = ddl.timeIntervalSince(anchorDate)
            guard gap >= minBuffer && gap <= maxBuffer else { continue }
            // Prefer equal or next-tier CCF venues (A/B for A, A/B/C for B/C)
            if source.rank == .A && cand.rank == .C { continue }

            let gapDays = Int((gap / 86400.0).rounded())
            let conciseAbbr = cand.abbr.contains("/") ? "Journal-First" : cand.abbr
            candidates.append(RelayRecommendation(
                id: "relay-\(cand.id)",
                targetItemID: cand.id,
                abbr: conciseAbbr,
                rank: cand.rank,
                milestoneLabel: cand.milestoneKind.label,
                gapDaysAfterDecision: gapDays,
                targetDate: ddl
            ))
        }

        candidates.sort { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            return (a.gapDaysAfterDecision ?? 999) < (b.gapDaysAfterDecision ?? 999)
        }

        var topRelays = Array(candidates.prefix(2))

        // Always append 1 top rolling CCF-A/B journal in the same domain as instant zero-wait Journal-First fallback
        if let topJournal = journalPool
            .filter({ $0.domain == source.domain && $0.rank <= .B })
            .sorted(by: { $0.rank < $1.rank })
            .first {
            topRelays.append(RelayRecommendation(
                id: "relay-j-\(topJournal.id)",
                targetItemID: topJournal.id,
                abbr: topJournal.abbr,
                rank: topJournal.rank,
                milestoneLabel: topJournal.journalFirstNote != nil ? "Journal-First 顶刊" : "常年滚动顶刊",
                gapDaysAfterDecision: nil,
                targetDate: nil
            ))
        }

        return (anchorDesc, topRelays)
    }
}

// MARK: - Quick Command Bar Parser ("+ tosem r1 45d" / "+ icse cr 2027-02-10")

public struct ParsedQuickCommand: Equatable, Sendable {
    public let venueAbbr: String
    public let domain: CCFDomain
    public let rank: CCFRank
    public let stageLabel: String
    public let deadline: Date
    public let note: String

    public var previewDescription: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return "回车创建：[\(rank.badgeText)] \(venueAbbr) · \(stageLabel) · 截止 \(f.string(from: deadline))"
    }
}

public enum QuickCommandParser {
    /// 判断搜索框输入是否为快速创建指令（以 `+` 或 `/` 开头）
    public static func isCommandInput(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("+") || trimmed.hasPrefix("/")
    }

    /// 解析形如 `+ tosem r1 45d 补RQ3消融实验` 或 `+ tse minor 2027-02-15` 的自然语言快捷指令
    public static func parse(
        _ raw: String,
        venueCatalog: [(abbr: String, domain: CCFDomain, rank: CCFRank)],
        now: Date = Date()
    ) -> ParsedQuickCommand? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("+") || trimmed.hasPrefix("/") else { return nil }
        trimmed.removeFirst()
        let tokens = trimmed
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard !tokens.isEmpty else { return nil }

        let rawVenue = tokens[0]
        let matchedVenue = venueCatalog.first {
            $0.abbr.caseInsensitiveCompare(rawVenue) == .orderedSame ||
            $0.abbr.lowercased().hasPrefix(rawVenue.lowercased())
        }
        let finalAbbr = matchedVenue?.abbr ?? rawVenue.uppercased()
        let finalDomain = matchedVenue?.domain ?? .SE
        let finalRank = matchedVenue?.rank ?? .A

        var stage = "Major Revision (R1)"
        var parsedDate: Date?
        var noteParts: [String] = []

        for token in tokens.dropFirst() {
            let lower = token.lowercased()
            if lower == "r1" || lower == "major" || lower == "大修" {
                stage = "Major Revision (R1)"
            } else if lower == "r2" || lower == "minor" || lower == "小修" {
                stage = "Minor Revision (R2)"
            } else if lower == "cr" || lower == "camera" || lower == "camera-ready" || lower == "终稿" {
                stage = "Camera Ready 终稿"
            } else if lower == "ae" || lower == "artifact" {
                stage = "Artifact Evaluation"
            } else if lower == "si" || lower == "特刊" {
                stage = "Journal 特刊投稿"
            } else if parsedDate == nil, let relDate = parseRelativeOffset(lower, from: now) {
                parsedDate = relDate
            } else if parsedDate == nil, let absDate = DeadlineTimeEngine.parseDeadlineDate(token, timezone: TimeZone.current.identifier) {
                parsedDate = absDate
            } else {
                noteParts.append(token)
            }
        }

        // Default to +30 days if user typed "+ tosem r1" before finishing the days token
        let finalDate = parsedDate ?? Calendar.current.date(byAdding: .day, value: 30, to: now) ?? now.addingTimeInterval(30 * 86400)
        return ParsedQuickCommand(
            venueAbbr: finalAbbr,
            domain: finalDomain,
            rank: finalRank,
            stageLabel: stage,
            deadline: finalDate,
            note: noteParts.joined(separator: " ")
        )
    }

    private static func parseRelativeOffset(_ token: String, from now: Date) -> Date? {
        var clean = token
        if clean.hasPrefix("+") { clean.removeFirst() }
        if clean.hasSuffix("d") || clean.hasSuffix("天") {
            let numStr = clean.replacingOccurrences(of: "d", with: "").replacingOccurrences(of: "天", with: "")
            if let days = Int(numStr), days > 0, days <= 730 {
                var comps = Calendar.current.dateComponents([.year, .month, .day], from: now.addingTimeInterval(Double(days) * 86400))
                comps.hour = 23
                comps.minute = 59
                comps.second = 59
                return Calendar.current.date(from: comps)
            }
        }
        if clean.hasSuffix("w") || clean.hasSuffix("周") {
            let numStr = clean.replacingOccurrences(of: "w", with: "").replacingOccurrences(of: "周", with: "")
            if let weeks = Int(numStr), weeks > 0, weeks <= 104 {
                return parseRelativeOffset("\(weeks * 7)d", from: now)
            }
        }
        return nil
    }
}
