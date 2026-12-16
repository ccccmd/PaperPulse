import Foundation

/// 科研工作投稿历程中的关键节点事件类型
public enum SubmissionEventKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case drafting = "drafting"
    case abstractRegistered = "abstractRegistered"
    case submitted = "submitted"
    case rebuttalSubmitted = "rebuttalSubmitted"
    case majorRevision = "majorRevision"
    case minorRevision = "minorRevision"
    case revisionSubmitted = "revisionSubmitted"
    case rejected = "rejected"
    case withdrawn = "withdrawn"
    case accepted = "accepted"
    case cameraReady = "cameraReady"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .drafting: return "立项 / 撰写准备"
        case .abstractRegistered: return "摘要占坑已锁"
        case .submitted: return "论文正式投递"
        case .rebuttalSubmitted: return "Rebuttal 已交"
        case .majorRevision: return "收到大修 (Major)"
        case .minorRevision: return "收到小修 (Minor)"
        case .revisionSubmitted: return "返修稿已提交"
        case .rejected: return "未录用 / 复盘转投"
        case .withdrawn: return "主动撤稿"
        case .accepted: return "论文录用 Accepted"
        case .cameraReady: return "Camera Ready 终稿"
        }
    }

    public var shortStatusBadge: String {
        switch self {
        case .drafting: return "准备投递"
        case .abstractRegistered: return "已交摘要"
        case .submitted: return "审稿中"
        case .rebuttalSubmitted: return "待放榜"
        case .majorRevision: return "大修返修中"
        case .minorRevision: return "小修返修中"
        case .revisionSubmitted: return "二审中"
        case .rejected: return "待转投"
        case .withdrawn: return "已撤稿"
        case .accepted: return "已录用 🎉"
        case .cameraReady: return "已完结 🎉"
        }
    }

    public var symbolName: String {
        switch self {
        case .drafting: return "doc.badge.gearshape"
        case .abstractRegistered: return "bookmark.circle.fill"
        case .submitted: return "paperplane.circle.fill"
        case .rebuttalSubmitted: return "bubble.left.and.bubble.right.fill"
        case .majorRevision: return "wrench.and.screwdriver.fill"
        case .minorRevision: return "paintbrush.pointed.fill"
        case .revisionSubmitted: return "arrow.up.doc.fill"
        case .rejected: return "arrow.uturn.right.circle.fill"
        case .withdrawn: return "minus.circle.fill"
        case .accepted: return "checkmark.seal.fill"
        case .cameraReady: return "sparkles"
        }
    }

    /// 该节点发生后，通常是否需要用户设定下一个待办截止时间（如准备投递截稿日、返修截止日、终稿截止日）
    public var expectsFollowUpDeadline: Bool {
        switch self {
        case .drafting, .abstractRegistered, .majorRevision, .minorRevision, .rejected, .accepted:
            return true
        case .submitted, .rebuttalSubmitted, .revisionSubmitted, .withdrawn, .cameraReady:
            return false
        }
    }

    public var defaultFollowUpDays: Int {
        switch self {
        case .drafting: return 30
        case .abstractRegistered: return 7
        case .majorRevision: return 45
        case .minorRevision: return 21
        case .rejected: return 30
        case .accepted: return 21 // Camera ready window
        default: return 30
        }
    }
}

/// 单条投稿历程时间轴事件记录
public struct SubmissionJourneyEvent: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var kind: SubmissionEventKind
    public var timestamp: Date
    public var venueAbbr: String
    public var rank: CCFRank
    public var manuscriptID: String?
    public var reviewScores: String? // e.g. "WA / WR / R" or "R1: Accept, R2: Minor"
    public var note: String

    public init(
        id: String = UUID().uuidString,
        kind: SubmissionEventKind,
        timestamp: Date = Date(),
        venueAbbr: String,
        rank: CCFRank,
        manuscriptID: String? = nil,
        reviewScores: String? = nil,
        note: String = ""
    ) {
        self.id = id
        self.kind = kind
        self.timestamp = timestamp
        self.venueAbbr = venueAbbr
        self.rank = rank
        self.manuscriptID = manuscriptID
        self.reviewScores = reviewScores
        self.note = note
    }
}

/// 一项具体的个人科研工作 / 论文项目（可跨越多个目标会议与期刊流转）
public struct ResearchWorkProject: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String             // 例如 "GraphRAG: 面向知识密集推理的检索增强"
    public var currentVenueAbbr: String  // 当前在投或拟投刊物，例如 "TPAMI"
    public var domain: CCFDomain
    public var currentRank: CCFRank
    public var nextDeadline: Date?       // 当前活跃待办截止时间（如返修截止日 / 拟投截稿日；审稿等待期可为空）
    public var createdAt: Date
    public var isArchived: Bool
    public var events: [SubmissionJourneyEvent]

    public init(
        id: String = UUID().uuidString,
        title: String,
        currentVenueAbbr: String,
        domain: CCFDomain = .MX,
        currentRank: CCFRank = .A,
        nextDeadline: Date? = nil,
        createdAt: Date = Date(),
        isArchived: Bool = false,
        events: [SubmissionJourneyEvent] = []
    ) {
        self.id = id
        self.title = title
        self.currentVenueAbbr = currentVenueAbbr
        self.domain = domain
        self.currentRank = currentRank
        self.nextDeadline = nextDeadline
        self.createdAt = createdAt
        self.isArchived = isArchived
        self.events = events
    }

    /// 按时间升序排列的完整投稿历程
    public var chronologicalEvents: [SubmissionJourneyEvent] {
        events.sorted { $0.timestamp < $1.timestamp }
    }

    /// 最新所处的投稿节点状态
    public var latestEvent: SubmissionJourneyEvent? {
        chronologicalEvents.last
    }

    public var currentStatusText: String {
        latestEvent?.kind.shortStatusBadge ?? "准备投递"
    }

    public var isAccepted: Bool {
        events.contains { $0.kind == .accepted || $0.kind == .cameraReady }
    }

    /// 经历过的不同刊物轨迹（例如 ["NeurIPS", "TPAMI"]）
    public var venueTrail: [String] {
        var trail: [String] = []
        for ev in chronologicalEvents {
            if trail.last?.caseInsensitiveCompare(ev.venueAbbr) != .orderedSame {
                trail.append(ev.venueAbbr)
            }
        }
        if trail.isEmpty {
            trail.append(currentVenueAbbr)
        }
        return trail
    }

    public var venueTrailSummary: String {
        let t = venueTrail
        if t.count <= 1 { return currentVenueAbbr }
        return t.joined(separator: " ➔ ")
    }

    /// 历时天数（从首条事件或创建时间至今）
    public func elapsedDays(to now: Date = Date()) -> Int {
        let start = chronologicalEvents.first?.timestamp ?? createdAt
        return max(1, Int(now.timeIntervalSince(start) / 86400.0) + 1)
    }

    /// 从旧版单次 CustomRevisionTask 无损迁移为完整科研工作项目
    public static func migrate(from legacy: CustomRevisionTask) -> ResearchWorkProject {
        let inferredKind: SubmissionEventKind
        let lower = legacy.stageLabel.lowercased()
        if lower.contains("minor") || lower.contains("小修") || lower.contains("r2") {
            inferredKind = .minorRevision
        } else if lower.contains("camera") || lower.contains("终稿") {
            inferredKind = .accepted
        } else if lower.contains("major") || lower.contains("大修") || lower.contains("r1") {
            inferredKind = .majorRevision
        } else {
            inferredKind = .drafting
        }

        let initialEvent = SubmissionJourneyEvent(
            kind: inferredKind,
            timestamp: Date(),
            venueAbbr: legacy.venueAbbr,
            rank: legacy.rank,
            note: legacy.notes.isEmpty ? legacy.stageLabel : legacy.notes
        )

        return ResearchWorkProject(
            id: legacy.id,
            title: legacy.title,
            currentVenueAbbr: legacy.venueAbbr,
            domain: legacy.domain,
            currentRank: legacy.rank,
            nextDeadline: legacy.isCompleted ? nil : legacy.deadline,
            isArchived: legacy.isCompleted,
            events: [initialEvent]
        )
    }
}
