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
            SprintChecklistItem(id: "art", title: "开源代码 / 匿名复现材料链接有效性"),
            SprintChecklistItem(id: "upload", title: "投稿系统终版 PDF 字体嵌入确认")
        ]
    }
}

public struct ActiveSprintConfig: Codable, Equatable, Sendable {
    public var targetWatchKey: String
    public var targetItemID: String?
    public var targetDisplayTitle: String
    public var checklist: [SprintChecklistItem]
    public var linkedPDFPath: String?
    public var pageLimit: Int

    public init(
        targetWatchKey: String,
        targetItemID: String? = nil,
        targetDisplayTitle: String,
        checklist: [SprintChecklistItem] = SprintChecklistItem.defaultConferenceChecklist,
        linkedPDFPath: String? = nil,
        pageLimit: Int = 10
    ) {
        self.targetWatchKey = targetWatchKey
        self.targetItemID = targetItemID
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
    /// 基于当前会议的放榜日（Decision Date，若暂无则以截稿日+75天推算），推荐放榜后 8~110 天黄金改稿窗内的同领域接力目标
    public static func recommendRelayTargets(
        for source: TrackedDisplayItem,
        conferencePool: [TrackedDisplayItem],
        specialIssuePool: [TrackedDisplayItem],
        journalPool: [TrackedDisplayItem]
    ) -> (anchorLabel: String, relays: [RelayRecommendation]) {
        guard source.category == .conferenceSubmission || source.category == .notificationAndRebuttal else {
            return ("", [])
        }

        let decisionStageDate = source.stages.first(where: { $0.kind == .decisionNotification })?.date
        let anchorDate: Date
        let anchorDesc: String
        if let dec = decisionStageDate,
           (source.category == .notificationAndRebuttal || dec > (source.targetDate ?? .distantPast)) {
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

        let minBuffer: TimeInterval = 8 * 86400
        let maxBuffer: TimeInterval = 110 * 86400

        // Deduplicate multi-round candidates of the same venue by watchKey (keep earliest valid round)
        var bestByWatchKey: [String: RelayRecommendation] = [:]

        for cand in (conferencePool + specialIssuePool) {
            guard cand.domain == source.domain,
                  cand.watchKey != source.watchKey,
                  let ddl = cand.targetDate else {
                continue
            }
            let gap = ddl.timeIntervalSince(anchorDate)
            guard gap >= minBuffer && gap <= maxBuffer else { continue }
            if source.rank == .A && cand.rank == .C { continue }

            let gapDays = Int((gap / 86400.0).rounded())
            let conciseAbbr = cand.abbr.contains("/") ? "Journal-First" : cand.abbr
            let rec = RelayRecommendation(
                id: "relay-\(cand.id)",
                targetItemID: cand.id,
                abbr: conciseAbbr,
                rank: cand.rank,
                milestoneLabel: cand.milestoneKind.label,
                gapDaysAfterDecision: gapDays,
                targetDate: ddl
            )
            if let existing = bestByWatchKey[cand.watchKey] {
                if (rec.gapDaysAfterDecision ?? 999) < (existing.gapDaysAfterDecision ?? 999) {
                    bestByWatchKey[cand.watchKey] = rec
                }
            } else {
                bestByWatchKey[cand.watchKey] = rec
            }
        }

        let candidates = bestByWatchKey.values.sorted { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            return (a.gapDaysAfterDecision ?? 999) < (b.gapDaysAfterDecision ?? 999)
        }

        var topRelays = Array(candidates.prefix(2))

        // Always append 1 top rolling CCF-A/B journal in the same domain as instant zero-wait fallback (deduplicating against open SIs already in topRelays)
        if let topJournal = journalPool
            .filter({ j in
                j.domain == source.domain &&
                j.rank <= .B &&
                !topRelays.contains(where: { $0.abbr.caseInsensitiveCompare(j.abbr) == .orderedSame })
            })
            .sorted(by: { a, b in
                if a.rank != b.rank { return a.rank < b.rank }
                return a.abbr.localizedCaseInsensitiveCompare(b.abbr) == .orderedAscending
            })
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

// MARK: - Quick Command Bar Parser ("+ tpami r1 45d" / "+ neurips sub 2027-05-15")

public struct ParsedQuickCommand: Equatable, Sendable {
    public let venueAbbr: String
    public let domain: CCFDomain
    public let rank: CCFRank
    public let stageLabel: String
    public let eventKind: SubmissionEventKind
    public let deadline: Date
    public let note: String

    public init(
        venueAbbr: String,
        domain: CCFDomain,
        rank: CCFRank,
        stageLabel: String,
        eventKind: SubmissionEventKind = .majorRevision,
        deadline: Date,
        note: String
    ) {
        self.venueAbbr = venueAbbr
        self.domain = domain
        self.rank = rank
        self.stageLabel = stageLabel
        self.eventKind = eventKind
        self.deadline = deadline
        self.note = note
    }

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

    /// 解析形如 `+ tpami r1 45d 补充消融实验` 或 `+ neurips cr 2027-09-20` 的自然语言快捷指令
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
        let rawLower = rawVenue.lowercased()

        // 1. Exact full match FIRST across entire catalog (prevents "IS" from being hijacked by "IST"/"ISSTA")
        let exactMatch = venueCatalog
            .filter { $0.abbr.caseInsensitiveCompare(rawVenue) == .orderedSame }
            .min { $0.rank < $1.rank }

        // 2. Parenthesized alias token match (e.g. "+ emse" -> "ESE (EMSE)", "+ jcscw" -> "CSCW (JCSCW)")
        let aliasMatch: (abbr: String, domain: CCFDomain, rank: CCFRank)? = exactMatch != nil ? nil : venueCatalog.first { entry in
            let aliasTokens = entry.abbr
                .lowercased()
                .split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" && $0 != "&" })
                .map(String.init)
            return aliasTokens.contains(rawLower)
        }

        // 3. Prefix match ONLY if neither exact nor alias matched (prefer shorter abbr & higher CCF rank)
        let prefixMatch: (abbr: String, domain: CCFDomain, rank: CCFRank)? = (exactMatch != nil || aliasMatch != nil) ? nil : venueCatalog
            .filter { $0.abbr.lowercased().hasPrefix(rawLower) }
            .min { a, b in
                if a.rank != b.rank { return a.rank < b.rank }
                return a.abbr.count < b.abbr.count
            }

        let matchedVenue = exactMatch ?? aliasMatch ?? prefixMatch
        let finalAbbr = matchedVenue?.abbr ?? rawVenue.uppercased()
        let finalDomain = matchedVenue?.domain ?? .MX
        let finalRank = matchedVenue?.rank ?? .A

        var stage = "Major Revision (R1)"
        var eventKind: SubmissionEventKind = .majorRevision
        var parsedDate: Date?
        var noteParts: [String] = []

        for token in tokens.dropFirst() {
            let lower = token.lowercased()
            if lower == "r1" || lower == "major" || lower == "大修" {
                stage = "Major Revision (R1)"
                eventKind = .majorRevision
            } else if lower == "r2" || lower == "minor" || lower == "小修" {
                stage = "Minor Revision (R2)"
                eventKind = .minorRevision
            } else if lower == "cr" || lower == "camera" || lower == "camera-ready" || lower == "终稿" {
                stage = "Camera Ready 终稿"
                eventKind = .accepted
            } else if lower == "ae" || lower == "artifact" {
                stage = "Artifact Evaluation"
                eventKind = .accepted
            } else if lower == "si" || lower == "特刊" {
                stage = "Journal 特刊投稿"
                eventKind = .drafting
            } else if lower == "sub" || lower == "submit" || lower == "draft" || lower == "投稿" || lower == "拟投" {
                stage = "论文投递截稿"
                eventKind = .drafting
            } else if lower == "abs" || lower == "abstract" || lower == "摘要" {
                stage = "摘要占坑截止"
                eventKind = .abstractRegistered
            } else if lower == "reb" || lower == "rebuttal" {
                stage = "Rebuttal 提交截止"
                eventKind = .submitted
            } else if parsedDate == nil, let relDate = parseRelativeOffset(lower, from: now) {
                parsedDate = relDate
            } else if parsedDate == nil, let absDate = DeadlineTimeEngine.parseDeadlineDate(token, timezone: TimeZone.current.identifier) {
                parsedDate = absDate
            } else {
                noteParts.append(token)
            }
        }

        let defaultDays = eventKind.defaultFollowUpDays
        let finalDate = parsedDate
            ?? parseRelativeOffset("\(defaultDays)d", from: now)
            ?? Calendar.current.date(byAdding: .day, value: defaultDays, to: now)
            ?? now.addingTimeInterval(Double(defaultDays) * 86400)
        return ParsedQuickCommand(
            venueAbbr: finalAbbr,
            domain: finalDomain,
            rank: finalRank,
            stageLabel: stage,
            eventKind: eventKind,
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
