import Foundation

// MARK: - 1. Deadline Collision Radar (Detects +-5d Crunch-Week Collisions Across Watched Venues & Personal Submissions)

public struct DeadlineCollisionAlert: Identifiable, Equatable, Sendable {
    public var id: String { otherItemID }
    public let otherItemID: String
    public let otherAbbr: String
    public let otherLabel: String
    public let otherRank: CCFRank
    public let gapHours: Double
    public let isPersonalWork: Bool

    public var summaryText: String {
        let absDays = Int(round(abs(gapHours) / 24.0))
        if abs(gapHours) < 18.0 {
            return "与 \(otherAbbr) (\(otherLabel)) 同日撞期"
        } else if absDays <= 1 {
            return "与 \(otherAbbr) (\(otherLabel)) 仅隔 1 天"
        } else {
            return "与 \(otherAbbr) (\(otherLabel)) 仅隔 \(absDays) 天"
        }
    }
}

// MARK: - 2. Cross-Platform Portable Workspace Backup DTO (100% Interoperable macOS <-> Windows JSON)

public struct PortableEventDTO: Codable, Equatable, Sendable {
    public var id: String
    public var kind: String
    public var timestampISO: String
    public var venueAbbr: String
    public var rank: String
    public var manuscriptId: String?
    public var reviewScores: String?
    public var note: String

    public init(
        id: String,
        kind: String,
        timestampISO: String,
        venueAbbr: String,
        rank: String,
        manuscriptId: String?,
        reviewScores: String?,
        note: String
    ) {
        self.id = id
        self.kind = kind
        self.timestampISO = timestampISO
        self.venueAbbr = venueAbbr
        self.rank = rank
        self.manuscriptId = manuscriptId
        self.reviewScores = reviewScores
        self.note = note
    }
}

public struct PortableWorkDTO: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var currentVenueAbbr: String
    public var domain: String
    public var currentRank: String
    public var nextDeadlineISO: String?
    public var createdAtISO: String
    public var isArchived: Bool
    public var events: [PortableEventDTO]

    public init(
        id: String,
        title: String,
        currentVenueAbbr: String,
        domain: String,
        currentRank: String,
        nextDeadlineISO: String?,
        createdAtISO: String,
        isArchived: Bool,
        events: [PortableEventDTO]
    ) {
        self.id = id
        self.title = title
        self.currentVenueAbbr = currentVenueAbbr
        self.domain = domain
        self.currentRank = currentRank
        self.nextDeadlineISO = nextDeadlineISO
        self.createdAtISO = createdAtISO
        self.isArchived = isArchived
        self.events = events
    }
}

public struct PortableBackupArchive: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var exportedAtISO: String
    public var platform: String
    public var watchedVenueKeys: [String]
    public var enabledDomains: [String]
    public var enabledRanks: [String]
    public var reminderLeadDays: [Int]
    public var researchWorks: [PortableWorkDTO]

    public init(
        schemaVersion: Int = 1,
        exportedAtISO: String,
        platform: String,
        watchedVenueKeys: [String],
        enabledDomains: [String],
        enabledRanks: [String],
        reminderLeadDays: [Int],
        researchWorks: [PortableWorkDTO]
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAtISO = exportedAtISO
        self.platform = platform
        self.watchedVenueKeys = watchedVenueKeys
        self.enabledDomains = enabledDomains
        self.enabledRanks = enabledRanks
        self.reminderLeadDays = reminderLeadDays
        self.researchWorks = researchWorks
    }
}

public enum WorkspaceBackupAndCollisionEngine {

    /// 检测目标条目未来截止日 ±5 天内是否与用户的其他「★ 关注会议/特刊」或「✍️ 在研个人投稿」发生撞期
    public static func detectCollisions(
        for item: TrackedDisplayItem,
        candidates: [TrackedDisplayItem],
        now: Date,
        windowDays: Double = 5.0
    ) -> [DeadlineCollisionAlert] {
        guard let target = item.targetDate, target > now else { return [] }
        let maxGapSec = windowDays * 86400.0
        var alerts: [DeadlineCollisionAlert] = []
        var seenWatchKeys = Set<String>([item.watchKey])

        for other in candidates where other.id != item.id {
            guard let otherDate = other.targetDate, otherDate > now else { continue }
            guard !seenWatchKeys.contains(other.watchKey) else { continue }

            let gapSec = otherDate.timeIntervalSince(target)
            guard abs(gapSec) <= maxGapSec else { continue }
            seenWatchKeys.insert(other.watchKey)

            let label: String = {
                if let work = other.workProject {
                    return work.currentStatusText
                }
                return other.milestoneKind.label
            }()

            alerts.append(
                DeadlineCollisionAlert(
                    otherItemID: other.id,
                    otherAbbr: other.abbr,
                    otherLabel: label,
                    otherRank: other.rank,
                    gapHours: gapSec / 3600.0,
                    isPersonalWork: other.category == .personalRevision
                )
            )
        }

        alerts.sort { a, b in
            if a.isPersonalWork != b.isPersonalWork { return a.isPersonalWork }
            return abs(a.gapHours) < abs(b.gapHours)
        }
        return Array(alerts.prefix(2))
    }

    // MARK: - Portable Cross-Platform JSON Export & Merge Import

    public static func formatISO8601(_ date: Date) -> String {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime]
        return fmt.string(from: date)
    }

    public static func parseISO8601(_ raw: String?) -> Date? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let withFrac = ISO8601DateFormatter()
        withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFrac.date(from: raw) {
            return d
        }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: raw)
    }

    public static func parseEventKindCaseInsensitive(_ raw: String) -> SubmissionEventKind {
        if let exact = SubmissionEventKind(rawValue: raw) {
            return exact
        }
        if let match = SubmissionEventKind.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(raw) == .orderedSame }) {
            return match
        }
        return .drafting
    }

    public static func exportBackupJSON(
        preferences: UserPreferences,
        researchWorks: [ResearchWorkProject],
        now: Date = Date()
    ) throws -> Data {
        let worksDTO: [PortableWorkDTO] = researchWorks.map { w in
            PortableWorkDTO(
                id: w.id,
                title: w.title,
                currentVenueAbbr: w.currentVenueAbbr,
                domain: w.domain.rawValue,
                currentRank: w.currentRank.rawValue,
                nextDeadlineISO: w.nextDeadline.map(formatISO8601),
                createdAtISO: formatISO8601(w.createdAt),
                isArchived: w.isArchived,
                events: w.events.map { ev in
                    PortableEventDTO(
                        id: ev.id,
                        kind: ev.kind.rawValue,
                        timestampISO: formatISO8601(ev.timestamp),
                        venueAbbr: ev.venueAbbr,
                        rank: ev.rank.rawValue,
                        manuscriptId: ev.manuscriptID,
                        reviewScores: ev.reviewScores,
                        note: ev.note
                    )
                }
            )
        }

        let archive = PortableBackupArchive(
            schemaVersion: 1,
            exportedAtISO: formatISO8601(now),
            platform: "macOS",
            watchedVenueKeys: preferences.watchedVenueKeys.sorted(),
            enabledDomains: preferences.enabledDomains.map(\.rawValue).sorted(),
            enabledRanks: preferences.enabledRanks.map(\.rawValue).sorted(),
            reminderLeadDays: preferences.reminderLeadDays,
            researchWorks: worksDTO
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(archive)
    }

    public static func importBackupJSON(
        data: Data,
        existingPreferences: UserPreferences,
        existingWorks: [ResearchWorkProject]
    ) throws -> (mergedPreferences: UserPreferences, mergedWorks: [ResearchWorkProject], importedWorkCount: Int, importedWatchCount: Int) {
        let archive = try JSONDecoder().decode(PortableBackupArchive.self, from: data)
        var prefs = existingPreferences

        var addedWatches = 0
        for key in archive.watchedVenueKeys where !key.isEmpty {
            if prefs.watchedVenueKeys.insert(key).inserted {
                addedWatches += 1
            }
        }

        let parsedDomains = Set(archive.enabledDomains.compactMap { CCFDomain(rawValue: $0.uppercased()) })
        if !parsedDomains.isEmpty {
            prefs.enabledDomains = parsedDomains
        }
        let parsedRanks = Set(archive.enabledRanks.compactMap { CCFRank(rawValue: $0.uppercased()) })
        if !parsedRanks.isEmpty {
            prefs.enabledRanks = parsedRanks
        }
        let sanitizedLeadDays = Set(archive.reminderLeadDays.filter { (1...365).contains($0) }).sorted(by: >)
        if !sanitizedLeadDays.isEmpty {
            prefs.reminderLeadDays = sanitizedLeadDays
        }

        var worksByID: [String: ResearchWorkProject] = [:]
        var orderedIDs: [String] = []
        for w in existingWorks {
            if worksByID[w.id] == nil {
                orderedIDs.append(w.id)
            }
            worksByID[w.id] = w
        }
        var importedCount = 0

        for dto in archive.researchWorks {
            let trimmedWorkID = dto.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeWorkID = trimmedWorkID.isEmpty ? UUID().uuidString : trimmedWorkID
            let dom = CCFDomain(rawValue: dto.domain.uppercased()) ?? .MX
            let rank = CCFRank(rawValue: dto.currentRank.uppercased()) ?? .A
            let created = parseISO8601(dto.createdAtISO) ?? Date()
            let nextDDL = parseISO8601(dto.nextDeadlineISO)
            var seenEventIDs = Set<String>()
            let events: [SubmissionJourneyEvent] = dto.events.map { ev in
                let trimmedEvID = ev.id.trimmingCharacters(in: .whitespacesAndNewlines)
                let safeEvID: String
                if trimmedEvID.isEmpty || !seenEventIDs.insert(trimmedEvID).inserted {
                    let freshID = UUID().uuidString
                    seenEventIDs.insert(freshID)
                    safeEvID = freshID
                } else {
                    safeEvID = trimmedEvID
                }
                return SubmissionJourneyEvent(
                    id: safeEvID,
                    kind: parseEventKindCaseInsensitive(ev.kind),
                    timestamp: parseISO8601(ev.timestampISO) ?? created,
                    venueAbbr: ev.venueAbbr,
                    rank: CCFRank(rawValue: ev.rank.uppercased()) ?? rank,
                    manuscriptID: ev.manuscriptId,
                    reviewScores: ev.reviewScores,
                    note: ev.note
                )
            }

            let reconstructed = ResearchWorkProject(
                id: safeWorkID,
                title: dto.title,
                currentVenueAbbr: dto.currentVenueAbbr,
                domain: dom,
                currentRank: rank,
                nextDeadline: nextDDL,
                createdAt: created,
                isArchived: dto.isArchived,
                events: events
            )

            if worksByID[safeWorkID] == nil {
                orderedIDs.insert(safeWorkID, at: 0)
            }
            worksByID[safeWorkID] = reconstructed
            importedCount += 1
        }

        let mergedWorks = orderedIDs.compactMap { worksByID[$0] }
        return (prefs, mergedWorks, importedCount, addedWatches)
    }
}
