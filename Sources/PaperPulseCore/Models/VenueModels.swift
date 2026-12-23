import Foundation

// MARK: - Raw CCFDDL JSON Schemas

public struct RawRankInfo: Codable, Sendable {
    public let ccf: String?
    public let core: String?
    public let thcpl: String?

    public init(ccf: String? = nil, core: String? = nil, thcpl: String? = nil) {
        self.ccf = ccf
        self.core = core
        self.thcpl = thcpl
    }
}

public struct RawTimelineNode: Codable, Sendable {
    public let abstract_deadline: String?
    public let deadline: String?
    public let rebuttal_deadline: String?
    public let decision_deadline: String?
    public let comment: String?

    public init(
        abstract_deadline: String? = nil,
        deadline: String? = nil,
        rebuttal_deadline: String? = nil,
        decision_deadline: String? = nil,
        comment: String? = nil
    ) {
        self.abstract_deadline = abstract_deadline
        self.deadline = deadline
        self.rebuttal_deadline = rebuttal_deadline
        self.decision_deadline = decision_deadline
        self.comment = comment
    }
}

public struct RawConferenceEdition: Codable, Sendable {
    public let year: Int
    public let id: String
    public let link: String?
    public let timeline: [RawTimelineNode]?
    public let timezone: String?
    public let date: String?
    public let place: String?

    public init(
        year: Int,
        id: String,
        link: String? = nil,
        timeline: [RawTimelineNode]? = nil,
        timezone: String? = nil,
        date: String? = nil,
        place: String? = nil
    ) {
        self.year = year
        self.id = id
        self.link = link
        self.timeline = timeline
        self.timezone = timezone
        self.date = date
        self.place = place
    }
}

public struct RawConferenceVenue: Codable, Sendable {
    public let title: String
    public let description: String?
    public let sub: String
    public let rank: RawRankInfo
    public let dblp: String?
    public let confs: [RawConferenceEdition]
    public let conference_key: String?

    public init(
        title: String,
        description: String? = nil,
        sub: String,
        rank: RawRankInfo,
        dblp: String? = nil,
        confs: [RawConferenceEdition],
        conference_key: String? = nil
    ) {
        self.title = title
        self.description = description
        self.sub = sub
        self.rank = rank
        self.dblp = dblp
        self.confs = confs
        self.conference_key = conference_key
    }

    /// 跨学科无碰撞唯一标识（区分例如 SC/fse 与 SE/fse、DS/sec 与 SC/sec）
    public var normalizedAcceptanceKey: String {
        if let key = conference_key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            return key.lowercased()
        }
        return "\(sub.lowercased())/\((dblp ?? title).lowercased())"
    }
}

public struct RawAcceptanceYear: Codable, Sendable {
    public let year: Int
    public let submitted: Int?
    public let accepted: Int?
    public let str: String?
    public let rate: Double?
    public let source: String?

    public init(
        year: Int,
        submitted: Int? = nil,
        accepted: Int? = nil,
        str: String? = nil,
        rate: Double? = nil,
        source: String? = nil
    ) {
        self.year = year
        self.submitted = submitted
        self.accepted = accepted
        self.str = str
        self.rate = rate
        self.source = source
    }
}

public struct RawAcceptanceVenue: Codable, Sendable {
    public let title: String
    public let accept_rates: [RawAcceptanceYear]
    public let conference_key: String?

    public init(
        title: String,
        accept_rates: [RawAcceptanceYear],
        conference_key: String? = nil
    ) {
        self.title = title
        self.accept_rates = accept_rates
        self.conference_key = conference_key
    }

    public var normalizedAcceptanceKey: String {
        if let key = conference_key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            return key.lowercased()
        }
        return title.lowercased()
    }
}

// MARK: - Journal & Special Issue Models

public struct JournalVenue: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let abbr: String
    public let title: String
    public let sub: String
    public let rank: String
    public let publisher: String
    public let url: String
    public let cfpUrl: String?
    public let journalFirst: String?
    public let cycle: String

    public var domain: CCFDomain { CCFDomain(rawValue: sub) ?? .MX }
    public var ccfRank: CCFRank { CCFRank(rawValue: rank) ?? .N }
}

public struct SpecialIssueNotice: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let journalAbbr: String
    public let sub: String
    public let rank: String
    public let kind: String // "specialIssue" | "journalFirst"
    public let title: String
    public let deadline: String
    public let timezone: String
    public let url: String
    public let isExtended: Bool
    public let source: String

    public init(
        id: String,
        journalAbbr: String,
        sub: String,
        rank: String,
        kind: String,
        title: String,
        deadline: String,
        timezone: String,
        url: String,
        isExtended: Bool,
        source: String
    ) {
        self.id = id
        self.journalAbbr = journalAbbr
        self.sub = sub
        self.rank = rank
        self.kind = kind
        self.title = title
        self.deadline = deadline
        self.timezone = timezone
        self.url = url
        self.isExtended = isExtended
        self.source = source
    }

    public var domain: CCFDomain { CCFDomain(rawValue: sub) ?? .MX }
    public var ccfRank: CCFRank { CCFRank(rawValue: rank) ?? .B }
    public var milestoneKind: MilestoneKind {
        kind == "journalFirst" ? .journalFirst : .specialIssue
    }
}

// MARK: - Personal Revision & Feed Diff Notice Models

public struct CustomRevisionTask: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var venueAbbr: String
    public var domain: CCFDomain
    public var rank: CCFRank
    public var stageLabel: String // e.g. "Major Revision (R1)", "Minor Revision", "Camera Ready"
    public var deadline: Date
    public var portalURL: String?
    public var notes: String
    public var isCompleted: Bool

    public init(
        id: String = UUID().uuidString,
        title: String,
        venueAbbr: String,
        domain: CCFDomain = .MX,
        rank: CCFRank = .A,
        stageLabel: String = "Major Revision",
        deadline: Date,
        portalURL: String? = nil,
        notes: String = "",
        isCompleted: Bool = false
    ) {
        self.id = id
        self.title = title
        self.venueAbbr = venueAbbr
        self.domain = domain
        self.rank = rank
        self.stageLabel = stageLabel
        self.deadline = deadline
        self.portalURL = portalURL
        self.notes = notes
        self.isCompleted = isCompleted
    }
}

public struct FeedDiffNotice: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var venueTitle: String
    public var summary: String
    public var detectedAt: Date
    public var relatedLink: String?
    public var isRead: Bool

    public init(
        id: String = UUID().uuidString,
        venueTitle: String,
        summary: String,
        detectedAt: Date = Date(),
        relatedLink: String? = nil,
        isRead: Bool = false
    ) {
        self.id = id
        self.venueTitle = venueTitle
        self.summary = summary
        self.detectedAt = detectedAt
        self.relatedLink = relatedLink
        self.isRead = isRead
    }
}

// MARK: - User Preferences

public struct UserPreferences: Codable, Equatable, Sendable {
    public static let legacyDefaultSEWatchlist: Set<String> = [
        "conf:SE:ICSE", "conf:SE:FSE", "conf:SE:ASE", "conf:SE:ISSTA",
        "journal:TOSEM", "journal:TSE", "journal:ESE (EMSE)"
    ]

    public var enabledDomains: Set<CCFDomain>
    public var enabledRanks: Set<CCFRank>
    public var watchedVenueKeys: Set<String>
    public var windowPinMode: WindowPinMode
    public var edgeDockSide: EdgeDockSide
    public var autoHideWhenDocked: Bool
    public var presentationPrivacyMode: Bool
    public var glassDarkness: Double
    public var reminderLeadDays: [Int]
    public var notifyAllWatchedAndRevisions: Bool
    public var enableDynamicEffects: Bool
    public var launchAtLogin: Bool
    public var hasMigratedNeutralWatchlist: Bool

    public init(
        enabledDomains: Set<CCFDomain> = Set(CCFDomain.allCases),
        enabledRanks: Set<CCFRank> = Set(CCFRank.standardTiers),
        watchedVenueKeys: Set<String> = [],
        windowPinMode: WindowPinMode = .alwaysOnTop,
        edgeDockSide: EdgeDockSide = .none,
        autoHideWhenDocked: Bool = false,
        presentationPrivacyMode: Bool = false,
        glassDarkness: Double = 0.42,
        reminderLeadDays: [Int] = [14, 7, 3, 1],
        notifyAllWatchedAndRevisions: Bool = true,
        enableDynamicEffects: Bool = true,
        launchAtLogin: Bool = false,
        hasMigratedNeutralWatchlist: Bool = true
    ) {
        self.enabledDomains = enabledDomains
        self.enabledRanks = enabledRanks
        self.watchedVenueKeys = watchedVenueKeys
        self.windowPinMode = windowPinMode
        self.edgeDockSide = edgeDockSide
        self.autoHideWhenDocked = autoHideWhenDocked
        self.presentationPrivacyMode = presentationPrivacyMode
        self.glassDarkness = glassDarkness
        self.reminderLeadDays = reminderLeadDays
        self.notifyAllWatchedAndRevisions = notifyAllWatchedAndRevisions
        self.enableDynamicEffects = enableDynamicEffects
        self.launchAtLogin = launchAtLogin
        self.hasMigratedNeutralWatchlist = hasMigratedNeutralWatchlist
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabledDomains = try c.decodeIfPresent(Set<CCFDomain>.self, forKey: .enabledDomains) ?? Set(CCFDomain.allCases)
        enabledRanks = try c.decodeIfPresent(Set<CCFRank>.self, forKey: .enabledRanks) ?? Set(CCFRank.standardTiers)
        let decodedWatch = try c.decodeIfPresent(Set<String>.self, forKey: .watchedVenueKeys) ?? []
        let migrated = try c.decodeIfPresent(Bool.self, forKey: .hasMigratedNeutralWatchlist) ?? false
        if !migrated && decodedWatch == Self.legacyDefaultSEWatchlist {
            watchedVenueKeys = []
        } else {
            watchedVenueKeys = decodedWatch
        }
        hasMigratedNeutralWatchlist = true
        windowPinMode = try c.decodeIfPresent(WindowPinMode.self, forKey: .windowPinMode) ?? .alwaysOnTop
        edgeDockSide = try c.decodeIfPresent(EdgeDockSide.self, forKey: .edgeDockSide) ?? .none
        autoHideWhenDocked = try c.decodeIfPresent(Bool.self, forKey: .autoHideWhenDocked) ?? false
        presentationPrivacyMode = try c.decodeIfPresent(Bool.self, forKey: .presentationPrivacyMode) ?? false
        glassDarkness = try c.decodeIfPresent(Double.self, forKey: .glassDarkness) ?? 0.42
        reminderLeadDays = try c.decodeIfPresent([Int].self, forKey: .reminderLeadDays) ?? [14, 7, 3, 1]
        notifyAllWatchedAndRevisions = try c.decodeIfPresent(Bool.self, forKey: .notifyAllWatchedAndRevisions) ?? true
        enableDynamicEffects = try c.decodeIfPresent(Bool.self, forKey: .enableDynamicEffects) ?? true
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
    }
}

// MARK: - Unified Display View Models

public struct LifecycleStagePoint: Identifiable, Equatable, Sendable {
    public let id: String
    public let kind: MilestoneKind
    public let label: String
    public let date: Date?
    public let isCompleted: Bool
    public let isCurrent: Bool

    public init(kind: MilestoneKind, label: String, date: Date?, isCompleted: Bool, isCurrent: Bool) {
        self.id = "\(kind.rawValue)-\(label)"
        self.kind = kind
        self.label = label
        self.date = date
        self.isCompleted = isCompleted
        self.isCurrent = isCurrent
    }
}

public struct AcceptanceYearPoint: Identifiable, Equatable, Sendable {
    public var id: Int { year }
    public let year: Int
    public let submitted: Int
    public let accepted: Int
    public let rate: Double // 0.0 ... 1.0

    public init(year: Int, submitted: Int, accepted: Int, rate: Double) {
        self.year = year
        self.submitted = submitted
        self.accepted = accepted
        self.rate = rate
    }

    public var ratePercentText: String {
        String(format: "%.1f%%", rate * 100.0)
    }
}

public enum TrackedCategory: String, Equatable, Sendable {
    case conferenceSubmission
    case notificationAndRebuttal
    case specialIssueAndJF
    case coreJournal
    case personalRevision
}

public struct TrackedDisplayItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let watchKey: String
    public let category: TrackedCategory
    public let abbr: String
    public let fullName: String
    public let yearLabel: String?
    public let domain: CCFDomain
    public let rank: CCFRank
    public let coreRank: String?
    public let thcplRank: String?
    public let milestoneKind: MilestoneKind
    public let roundComment: String?
    public let targetDate: Date?
    public let rawTimezone: String?
    public let place: String?
    public let dateRangeText: String?
    public let link: String
    public let cfpLink: String?
    public let publisher: String?
    public let journalFirstNote: String?
    public let cycleNote: String?
    public let isExtended: Bool
    public let stages: [LifecycleStagePoint]
    public let acceptanceHistory: [AcceptanceYearPoint]
    public let openSpecialIssues: [SpecialIssueNotice]
    public let revisionTask: CustomRevisionTask?
    public let workProject: ResearchWorkProject?

    public init(
        id: String,
        watchKey: String,
        category: TrackedCategory,
        abbr: String,
        fullName: String,
        yearLabel: String?,
        domain: CCFDomain,
        rank: CCFRank,
        coreRank: String?,
        thcplRank: String?,
        milestoneKind: MilestoneKind,
        roundComment: String?,
        targetDate: Date?,
        rawTimezone: String?,
        place: String?,
        dateRangeText: String?,
        link: String,
        cfpLink: String?,
        publisher: String?,
        journalFirstNote: String?,
        cycleNote: String?,
        isExtended: Bool,
        stages: [LifecycleStagePoint],
        acceptanceHistory: [AcceptanceYearPoint],
        openSpecialIssues: [SpecialIssueNotice],
        revisionTask: CustomRevisionTask?,
        workProject: ResearchWorkProject? = nil
    ) {
        self.id = id
        self.watchKey = watchKey
        self.category = category
        self.abbr = abbr
        self.fullName = fullName
        self.yearLabel = yearLabel
        self.domain = domain
        self.rank = rank
        self.coreRank = coreRank
        self.thcplRank = thcplRank
        self.milestoneKind = milestoneKind
        self.roundComment = roundComment
        self.targetDate = targetDate
        self.rawTimezone = rawTimezone
        self.place = place
        self.dateRangeText = dateRangeText
        self.link = link
        self.cfpLink = cfpLink
        self.publisher = publisher
        self.journalFirstNote = journalFirstNote
        self.cycleNote = cycleNote
        self.isExtended = isExtended
        self.stages = stages
        self.acceptanceHistory = acceptanceHistory
        self.openSpecialIssues = openSpecialIssues
        self.revisionTask = revisionTask
        self.workProject = workProject
    }
}
