import Foundation
import Combine

public enum SidebarSection: String, CaseIterable, Identifiable, Sendable {
    case overview = "overview"
    case notifications = "notifications"
    case conferences = "conferences"
    case journals = "journals"
    case revisions = "revisions"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .overview: return "近期紧急 & 关注"
        case .notifications: return "放榜 & Rebuttal"
        case .conferences: return "CCF 会议截稿"
        case .journals: return "核心期刊 & 特刊"
        case .revisions: return "我的工作 & 投稿历程"
        }
    }

    public var symbolName: String {
        switch self {
        case .overview: return "square.grid.2x2.fill"
        case .notifications: return "bell.badge.fill"
        case .conferences: return "building.columns.fill"
        case .journals: return "books.vertical.fill"
        case .revisions: return "square.and.pencil"
        }
    }
}

@MainActor
public final class CCFDataStore: ObservableObject {
    // UI State
    @Published public var isExpanded: Bool = true
    @Published public var expandedSections: Set<SidebarSection> = [.overview, .notifications]
    @Published public var activeSection: SidebarSection = .overview
    @Published public var hoveredItem: TrackedDisplayItem?
    @Published public var pinnedItem: TrackedDisplayItem?
    @Published public var searchText: String = ""
    @Published public var isShowingAddRevision: Bool = false
    @Published public var editingWorkIDForNewEvent: String?
    @Published public var prefilledRevisionVenue: String = ""
    @Published public var prefilledRevisionDomain: CCFDomain = .SE
    @Published public var prefilledRevisionRank: CCFRank = .A
    @Published public var prefilledTargetDeadline: Date?
    @Published public var isShowingSettings: Bool = false
    @Published public var isShowingDomainPopover: Bool = false

    // Data & Preferences
    @Published public var preferences: UserPreferences {
        didSet {
            service.saveJSON(preferences, fileName: "user_preferences.json")
            recomputeAll()
        }
    }
    @Published public var researchWorks: [ResearchWorkProject] {
        didSet {
            service.saveJSON(researchWorks, fileName: "research_works.json")
            recomputeAll()
        }
    }
    @Published public var revisionTasks: [CustomRevisionTask] {
        didSet {
            service.saveJSON(revisionTasks, fileName: "custom_revisions.json")
            recomputeAll()
        }
    }
    @Published public var diffNotices: [FeedDiffNotice] {
        didSet {
            service.saveJSON(diffNotices, fileName: "feed_diffs.json")
        }
    }
    @Published public var activeSprint: ActiveSprintConfig? {
        didSet {
            if let activeSprint {
                service.saveJSON(activeSprint, fileName: "active_sprint.json")
            } else {
                try? FileManager.default.removeItem(
                    at: service.storageDirectory.appendingPathComponent("active_sprint.json")
                )
            }
            refreshSprintPDFStatus()
        }
    }
    @Published public private(set) var sprintPDFStatus: LocalPDFPageStatus?
    @Published public private(set) var isScreenMirrored: Bool = false

    @Published public private(set) var now: Date = Date()
    @Published public private(set) var isSyncing: Bool = false
    @Published public private(set) var lastSyncDate: Date?
    @Published public var toastMessage: String?

    // Filtered Display Lists
    @Published public private(set) var overviewItems: [TrackedDisplayItem] = []
    @Published public private(set) var notificationItems: [TrackedDisplayItem] = []
    @Published public private(set) var conferenceItems: [TrackedDisplayItem] = []
    @Published public private(set) var specialIssueItems: [TrackedDisplayItem] = []
    @Published public private(set) var coreJournalItems: [TrackedDisplayItem] = []
    @Published public private(set) var personalRevisionItems: [TrackedDisplayItem] = []
    @Published public private(set) var allVenueSuggestions: [(abbr: String, domain: CCFDomain, rank: CCFRank)] = []

    private let service: CCFDataService
    private var snapshot: CCFLoadedSnapshot
    private var clockTimer: Timer?
    private var refreshTimer: Timer?

    public init(service: CCFDataService = CCFDataService()) {
        self.service = service
        self.snapshot = service.loadInitialSnapshot()
        self.preferences = service.loadUserFile(UserPreferences.self, fileName: "user_preferences.json") ?? UserPreferences()
        let loadedLegacy = service.loadUserFile([CustomRevisionTask].self, fileName: "custom_revisions.json") ?? []
        self.revisionTasks = loadedLegacy
        if let savedWorks = service.loadUserFile([ResearchWorkProject].self, fileName: "research_works.json") {
            self.researchWorks = savedWorks
        } else if !loadedLegacy.isEmpty {
            let migrated = loadedLegacy.map { ResearchWorkProject.migrate(from: $0) }
            self.researchWorks = migrated
            service.saveJSON(migrated, fileName: "research_works.json")
        } else {
            self.researchWorks = []
        }
        self.diffNotices = service.loadUserFile([FeedDiffNotice].self, fileName: "feed_diffs.json") ?? []
        self.activeSprint = service.loadUserFile(ActiveSprintConfig.self, fileName: "active_sprint.json")

        refreshSprintPDFStatus()
        recomputeAll()
        startTimers()

        Task {
            await refreshRemoteFeeds(silent: true)
        }
    }

    public var inspectedItem: TrackedDisplayItem? {
        pinnedItem ?? hoveredItem
    }

    public var unreadDiffCount: Int {
        diffNotices.filter { !$0.isRead }.count
    }

    public var urgentBadgeCount: Int {
        let allActive = conferenceItems + notificationItems + specialIssueItems + personalRevisionItems
        var seen = Set<String>()
        var count = 0
        for item in allActive where !seen.contains(item.id) {
            seen.insert(item.id)
            if DeadlineTimeEngine.isUrgent(item.targetDate, from: now) {
                count += 1
            }
        }
        return count
    }

    /// 是否应当隐藏敏感个人投稿标题（手动开启组会隐私模式，或系统正处于镜像投屏状态）
    public var isPrivacyMaskActive: Bool {
        preferences.presentationPrivacyMode || isScreenMirrored
    }

    public func updateScreenMirroringState(_ mirrored: Bool) {
        if isScreenMirrored != mirrored {
            isScreenMirrored = mirrored
        }
    }

    /// 当前正在冲刺的目标条目
    public var activeSprintItem: TrackedDisplayItem? {
        guard let key = activeSprint?.targetWatchKey else { return nil }
        let pool = personalRevisionItems + conferenceItems + specialIssueItems + notificationItems + overviewItems
        return pool.first(where: { $0.watchKey == key || $0.id == key })
    }

    /// 收起态窄胶囊顶部环形表盘所聚焦的首要目标（优先 Active Sprint，其次最近关注项）
    public var primaryAmbientTarget: TrackedDisplayItem? {
        if let sprintItem = activeSprintItem, sprintItem.targetDate != nil {
            return sprintItem
        }
        return overviewItems.first(where: { $0.targetDate != nil }) ?? conferenceItems.first
    }

    /// 搜索框实时解析出的快捷指令预览
    public var liveQuickCommandPreview: ParsedQuickCommand? {
        QuickCommandParser.parse(searchText, venueCatalog: allVenueSuggestions, now: now)
    }

    /// 执行搜索框中的一句话快捷创建指令（直接创建或追加至同名科研工作投稿历程）
    @discardableResult
    public func executeQuickCommandIfPresent() -> Bool {
        guard let cmd = liveQuickCommandPreview else { return false }
        let inferredKind: SubmissionEventKind
        let lowerStage = cmd.stageLabel.lowercased()
        if lowerStage.contains("minor") || lowerStage.contains("小修") {
            inferredKind = .minorRevision
        } else if lowerStage.contains("camera") || lowerStage.contains("终稿") {
            inferredKind = .accepted
        } else if lowerStage.contains("特刊") {
            inferredKind = .drafting
        } else {
            inferredKind = .majorRevision
        }

        let workTitle = cmd.note.isEmpty ? "\(cmd.venueAbbr) 在投工作" : cmd.note
        createResearchWork(
            title: workTitle,
            venueAbbr: cmd.venueAbbr,
            domain: cmd.domain,
            rank: cmd.rank,
            initialKind: inferredKind,
            eventDate: Date(),
            manuscriptID: nil,
            reviewScores: nil,
            note: cmd.stageLabel,
            nextDeadline: cmd.deadline
        )
        searchText = ""
        return true
    }

    // MARK: - Sprint / Crunch HUD Actions

    public func toggleActiveSprint(for item: TrackedDisplayItem) {
        if activeSprint?.targetWatchKey == item.watchKey {
            activeSprint = nil
            showToast("已退出冲刺模式")
        } else {
            let title = "\(item.abbr)\(item.yearLabel.map { " \($0)" } ?? "")"
            activeSprint = ActiveSprintConfig(
                targetWatchKey: item.watchKey,
                targetDisplayTitle: title
            )
            if !isWatched(item) && item.category != .personalRevision {
                preferences.watchedVenueKeys.insert(item.watchKey)
            }
            showToast("🔥 已开启 \(title) 截稿冲刺舱")
        }
    }

    public func toggleSprintChecklistItem(_ id: String) {
        guard var sprint = activeSprint,
              let idx = sprint.checklist.firstIndex(where: { $0.id == id }) else { return }
        sprint.checklist[idx].isDone.toggle()
        activeSprint = sprint
    }

    public func linkLocalPaperPDF(path: String, pageLimit: Int? = nil) {
        guard var sprint = activeSprint else { return }
        sprint.linkedPDFPath = path
        if let limit = pageLimit {
            sprint.pageLimit = max(1, limit)
        }
        activeSprint = sprint
        showToast("已绑定本地论文 PDF 页数监控")
    }

    public func adjustSprintPageLimit(delta: Int) {
        guard var sprint = activeSprint else { return }
        sprint.pageLimit = min(60, max(2, sprint.pageLimit + delta))
        activeSprint = sprint
    }

    public func refreshSprintPDFStatus() {
        guard let sprint = activeSprint else {
            sprintPDFStatus = nil
            return
        }
        sprintPDFStatus = LocalPDFPageInspector.inspect(
            pdfPath: sprint.linkedPDFPath,
            pageLimit: sprint.pageLimit
        )
    }

    /// 计算某会议放榜后的 Plan B 无缝转投接力推荐
    public func relayRecommendations(for item: TrackedDisplayItem) -> (anchorLabel: String, relays: [RelayRecommendation]) {
        ResubmissionRelayEngine.recommendRelayTargets(
            for: item,
            conferencePool: conferenceItems,
            specialIssuePool: specialIssueItems,
            journalPool: coreJournalItems
        )
    }

    public func jumpToRelayTarget(_ relay: RelayRecommendation) {
        let pool = conferenceItems + specialIssueItems + coreJournalItems + notificationItems
        if let match = pool.first(where: { $0.id == relay.targetItemID }) {
            pinnedItem = match
            hoveredItem = match
        }
    }

    /// 供 macOS 顶部状态栏展示的最近重点关注项
    public var menuBarSummaryText: String {
        if let top = overviewItems.first, let date = top.targetDate {
            let shortCD = DeadlineTimeEngine.formatCompactCountdown(to: date, from: now)
            return "\(top.abbr) · \(shortCD)"
        }
        if let topConf = conferenceItems.first, let date = topConf.targetDate {
            let shortCD = DeadlineTimeEngine.formatCompactCountdown(to: date, from: now)
            return "\(topConf.abbr) · \(shortCD)"
        }
        return "CCFGlass"
    }

    // MARK: - User Actions

    public func isWatched(_ item: TrackedDisplayItem) -> Bool {
        preferences.watchedVenueKeys.contains(item.watchKey)
    }

    public func toggleWatch(_ item: TrackedDisplayItem) {
        if preferences.watchedVenueKeys.contains(item.watchKey) {
            preferences.watchedVenueKeys.remove(item.watchKey)
            showToast("已取消关注 \(item.abbr)")
        } else {
            preferences.watchedVenueKeys.insert(item.watchKey)
            showToast("★ 已关注 \(item.abbr)，将提前推送提醒")
        }
        Task { await scheduleSystemNotifications() }
    }

    public func toggleRankFilter(_ rank: CCFRank) {
        if preferences.enabledRanks.contains(rank) {
            if preferences.enabledRanks.count > 1 {
                preferences.enabledRanks.remove(rank)
            }
        } else {
            preferences.enabledRanks.insert(rank)
        }
    }

    public func selectAllRanks() {
        preferences.enabledRanks = Set(CCFRank.standardTiers)
    }

    public func toggleDomain(_ domain: CCFDomain) {
        if preferences.enabledDomains.contains(domain) {
            if preferences.enabledDomains.count > 1 {
                preferences.enabledDomains.remove(domain)
            }
        } else {
            preferences.enabledDomains.insert(domain)
        }
    }

    public func enableAllTenDomains() {
        preferences.enabledDomains = Set(CCFDomain.allCases)
        showToast("已开启 CCF 全部 10 大计算机方向")
    }

    public func focusOnlySoftwareEngineering() {
        preferences.enabledDomains = [.SE]
        showToast("已聚焦「SE 软件工程/系统软件/程序设计语言」")
    }

    public func addRevisionTask(_ task: CustomRevisionTask) {
        let migrated = ResearchWorkProject.migrate(from: task)
        researchWorks.insert(migrated, at: 0)
        expandedSections.insert(.revisions)
        showToast("已创建科研工作历程：\(task.venueAbbr)")
        Task { await scheduleSystemNotifications() }
    }

    // MARK: - Research Work & Submission Journey Lifecycle Management

    /// 查找某个会议或特刊在当前库中的真实截稿时间，供新建/转投工作时自动预填
    public func suggestedDeadline(forVenueAbbr abbr: String) -> Date? {
        let clean = abbr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        if let conf = conferenceItems.first(where: { $0.abbr.caseInsensitiveCompare(clean) == .orderedSame }),
           let ddl = conf.targetDate {
            return ddl
        }
        if let si = specialIssueItems.first(where: { $0.abbr.caseInsensitiveCompare(clean) == .orderedSame }),
           let ddl = si.targetDate {
            return ddl
        }
        return nil
    }

    @discardableResult
    public func createResearchWork(
        title: String,
        venueAbbr: String,
        domain: CCFDomain,
        rank: CCFRank,
        initialKind: SubmissionEventKind,
        eventDate: Date = Date(),
        manuscriptID: String? = nil,
        reviewScores: String? = nil,
        note: String = "",
        nextDeadline: Date? = nil
    ) -> ResearchWorkProject {
        let event = SubmissionJourneyEvent(
            kind: initialKind,
            timestamp: eventDate,
            venueAbbr: venueAbbr,
            rank: rank,
            manuscriptID: nonEmpty(manuscriptID),
            reviewScores: nonEmpty(reviewScores),
            note: note
        )
        let work = ResearchWorkProject(
            title: title,
            currentVenueAbbr: venueAbbr,
            domain: domain,
            currentRank: rank,
            nextDeadline: nextDeadline,
            createdAt: eventDate,
            isArchived: false,
            events: [event]
        )
        researchWorks.insert(work, at: 0)
        expandedSections.insert(.revisions)
        if let item = personalRevisionItems.first(where: { $0.workProject?.id == work.id }) {
            pinnedItem = item
        }
        showToast("✍️ 已建立工作档案：\(title)")
        Task { await scheduleSystemNotifications() }
        return work
    }

    public func appendJourneyEvent(
        toWorkID workID: String,
        kind: SubmissionEventKind,
        eventDate: Date = Date(),
        venueAbbr: String,
        rank: CCFRank,
        manuscriptID: String? = nil,
        reviewScores: String? = nil,
        note: String = "",
        nextDeadline: Date? = nil
    ) {
        guard let idx = researchWorks.firstIndex(where: { $0.id == workID }) else { return }
        var updated = researchWorks[idx]
        let newEvent = SubmissionJourneyEvent(
            kind: kind,
            timestamp: eventDate,
            venueAbbr: venueAbbr,
            rank: rank,
            manuscriptID: nonEmpty(manuscriptID),
            reviewScores: nonEmpty(reviewScores),
            note: note
        )
        updated.events.append(newEvent)
        updated.currentVenueAbbr = venueAbbr
        updated.currentRank = rank

        // Update active deadline: clear previous deadline once submitted/cameraReady, or apply newly specified deadline
        if let nextDeadline {
            updated.nextDeadline = nextDeadline
        } else if !kind.expectsFollowUpDeadline {
            updated.nextDeadline = nil
        }

        researchWorks[idx] = updated
        if let refreshedItem = personalRevisionItems.first(where: { $0.workProject?.id == workID }) {
            pinnedItem = refreshedItem
        }
        let toastMsg = kind == .accepted
            ? "🎉 恭喜录用！已记入《\(updated.title)》历程"
            : "已记录新进展：\(venueAbbr) · \(kind.label)"
        showToast(toastMsg)
        Task { await scheduleSystemNotifications() }
    }

    public func deleteJourneyEvent(workID: String, eventID: String) {
        guard let idx = researchWorks.firstIndex(where: { $0.id == workID }) else { return }
        var updated = researchWorks[idx]
        guard updated.events.count > 1 else {
            showToast("至少保留一条初始历程记录，如需移除请删除整个工作")
            return
        }
        updated.events.removeAll { $0.id == eventID }
        if let latest = updated.latestEvent {
            updated.currentVenueAbbr = latest.venueAbbr
            updated.currentRank = latest.rank
        }
        researchWorks[idx] = updated
        if let refreshedItem = personalRevisionItems.first(where: { $0.workProject?.id == workID }) {
            pinnedItem = refreshedItem
        }
    }

    public func toggleWorkArchived(_ workID: String) {
        guard let idx = researchWorks.firstIndex(where: { $0.id == workID }) else { return }
        researchWorks[idx].isArchived.toggle()
        if researchWorks[idx].isArchived && pinnedItem?.workProject?.id == workID {
            pinnedItem = nil
        }
    }

    public func deleteResearchWork(_ workID: String) {
        researchWorks.removeAll { $0.id == workID }
        if pinnedItem?.workProject?.id == workID {
            pinnedItem = nil
        }
        showToast("已删除该科研工作档案")
    }

    public func toggleRevisionCompleted(_ id: String) {
        if researchWorks.contains(where: { $0.id == id }) {
            toggleWorkArchived(id)
            return
        }
        guard let idx = revisionTasks.firstIndex(where: { $0.id == id }) else { return }
        revisionTasks[idx].isCompleted.toggle()
        if pinnedItem?.revisionTask?.id == id {
            pinnedItem = nil
        }
    }

    public func deleteRevisionTask(_ id: String) {
        if researchWorks.contains(where: { $0.id == id }) {
            deleteResearchWork(id)
            return
        }
        revisionTasks.removeAll { $0.id == id }
        if pinnedItem?.revisionTask?.id == id {
            pinnedItem = nil
        }
        showToast("已移除该节点")
    }

    /// 打开新建科研工作 或 为现有工作记录新投稿进展的玻璃面板
    public func openQuickAddRevision(for item: TrackedDisplayItem? = nil, appendToWorkID: String? = nil) {
        editingWorkIDForNewEvent = appendToWorkID
        if let workID = appendToWorkID,
           let work = researchWorks.first(where: { $0.id == workID }) {
            prefilledRevisionVenue = item?.abbr ?? work.currentVenueAbbr
            prefilledRevisionDomain = item?.domain ?? work.domain
            prefilledRevisionRank = item?.rank ?? work.currentRank
            prefilledTargetDeadline = item?.targetDate
        } else if let item {
            if let work = item.workProject {
                editingWorkIDForNewEvent = work.id
                prefilledRevisionVenue = work.currentVenueAbbr
                prefilledRevisionDomain = work.domain
                prefilledRevisionRank = work.currentRank
                prefilledTargetDeadline = work.nextDeadline
            } else {
                prefilledRevisionVenue = item.abbr
                prefilledRevisionDomain = item.domain
                prefilledRevisionRank = item.rank
                prefilledTargetDeadline = item.targetDate
            }
        } else {
            prefilledRevisionVenue = "ICSE"
            prefilledRevisionDomain = .SE
            prefilledRevisionRank = .A
            prefilledTargetDeadline = suggestedDeadline(forVenueAbbr: "ICSE")
        }
        isExpanded = true
        isShowingSettings = false
        isShowingAddRevision = true
    }

    private func nonEmpty(_ raw: String?) -> String? {
        guard let t = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    public func markAllDiffNoticesRead() {
        for i in diffNotices.indices {
            diffNotices[i].isRead = true
        }
    }

    public func refreshRemoteFeeds(silent: Bool = false) async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        let (updated, newDiffs) = await service.fetchRemoteUpdates(
            previousSnapshot: snapshot,
            watchedKeys: preferences.watchedVenueKeys
        )
        self.snapshot = updated
        self.lastSyncDate = Date()
        if !newDiffs.isEmpty {
            self.diffNotices.insert(contentsOf: newDiffs, at: 0)
            await NotificationScheduler.shared.postImmediateDiffNotices(newDiffs)
        }
        recomputeAll()
        await scheduleSystemNotifications()
        if !silent {
            showToast(newDiffs.isEmpty ? "已同步最新 CCF 会议与期刊特刊数据" : "发现 \(newDiffs.count) 条最新截稿/特刊变更")
        }
    }

    public func scheduleSystemNotifications() async {
        let watchedTargets = (overviewItems + personalRevisionItems)
            .filter { isWatched($0) || $0.category == .personalRevision }
        await NotificationScheduler.shared.rescheduleReminders(
            items: watchedTargets,
            leadDays: preferences.reminderLeadDays,
            now: now
        )
    }

    public func showToast(_ text: String) {
        toastMessage = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if toastMessage == text {
                toastMessage = nil
            }
        }
    }

    // MARK: - Core Computation & Filtering

    public func recomputeAll() {
        now = Date()
        let (allSubs, allNotifs) = DeadlineTimeEngine.resolveConferenceItems(
            venues: snapshot.conferences,
            acceptanceMap: snapshot.acceptanceMap,
            now: now
        )

        // Build Special Issue items
        let allSIs: [TrackedDisplayItem] = snapshot.specialIssues.compactMap { si in
            guard let ddl = DeadlineTimeEngine.parseDeadlineDate(si.deadline, timezone: si.timezone),
                  ddl > now else {
                return nil
            }
            return TrackedDisplayItem(
                id: si.id,
                watchKey: "si:\(si.id)",
                category: .specialIssueAndJF,
                abbr: si.journalAbbr,
                fullName: si.title,
                yearLabel: nil,
                domain: si.domain,
                rank: si.ccfRank,
                coreRank: nil,
                thcplRank: nil,
                milestoneKind: si.milestoneKind,
                roundComment: si.source,
                targetDate: ddl,
                rawTimezone: si.timezone,
                place: nil,
                dateRangeText: nil,
                link: si.url,
                cfpLink: si.url,
                publisher: si.source,
                journalFirstNote: si.milestoneKind == .journalFirst ? si.title : nil,
                cycleNote: nil,
                isExtended: si.isExtended,
                stages: [],
                acceptanceHistory: [],
                openSpecialIssues: [si],
                revisionTask: nil
            )
        }
        .sorted { ($0.targetDate ?? .distantFuture) < ($1.targetDate ?? .distantFuture) }

        // Group open special issues by journal abbr
        var siByJournal: [String: [SpecialIssueNotice]] = [:]
        for si in snapshot.specialIssues {
            if let ddl = DeadlineTimeEngine.parseDeadlineDate(si.deadline, timezone: si.timezone), ddl > now {
                siByJournal[si.journalAbbr, default: []].append(si)
            }
        }

        // Build Core Journal items
        let allJournals: [TrackedDisplayItem] = snapshot.journals.map { j in
            let matchingSIs = siByJournal[j.abbr] ?? []
            let nearestSIDate = matchingSIs
                .compactMap { DeadlineTimeEngine.parseDeadlineDate($0.deadline, timezone: $0.timezone) }
                .min()
            return TrackedDisplayItem(
                id: j.id,
                watchKey: "journal:\(j.abbr)",
                category: .coreJournal,
                abbr: j.abbr,
                fullName: j.title,
                yearLabel: nil,
                domain: j.domain,
                rank: j.ccfRank,
                coreRank: nil,
                thcplRank: nil,
                milestoneKind: matchingSIs.isEmpty ? .rollingJournal : .specialIssue,
                roundComment: j.cycle,
                targetDate: nearestSIDate,
                rawTimezone: matchingSIs.first?.timezone,
                place: nil,
                dateRangeText: nil,
                link: j.url,
                cfpLink: j.cfpUrl ?? j.url,
                publisher: j.publisher,
                journalFirstNote: j.journalFirst,
                cycleNote: j.cycle,
                isExtended: matchingSIs.contains(where: \.isExtended),
                stages: [],
                acceptanceHistory: [],
                openSpecialIssues: matchingSIs,
                revisionTask: nil
            )
        }

        // Build Personal Research Work & Submission Journey items
        let allRevs: [TrackedDisplayItem] = researchWorks
            .filter { !$0.isArchived }
            .sorted { a, b in
                switch (a.nextDeadline, b.nextDeadline) {
                case let (da?, db?):
                    return da < db
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    let ta = a.latestEvent?.timestamp ?? a.createdAt
                    let tb = b.latestEvent?.timestamp ?? b.createdAt
                    return ta > tb
                }
            }
            .map { work in
                TrackedDisplayItem(
                    id: "work-\(work.id)",
                    watchKey: "work:\(work.id)",
                    category: .personalRevision,
                    abbr: work.currentVenueAbbr,
                    fullName: work.title,
                    yearLabel: nil,
                    domain: work.domain,
                    rank: work.currentRank,
                    coreRank: nil,
                    thcplRank: nil,
                    milestoneKind: .personalRevision,
                    roundComment: work.currentStatusText,
                    targetDate: work.nextDeadline,
                    rawTimezone: TimeZone.current.identifier,
                    place: nil,
                    dateRangeText: nil,
                    link: "https://ccfddl.com/",
                    cfpLink: nil,
                    publisher: nil,
                    journalFirstNote: work.latestEvent?.note,
                    cycleNote: work.venueTrailSummary,
                    isExtended: false,
                    stages: [],
                    acceptanceHistory: [],
                    openSpecialIssues: [],
                    revisionTask: nil,
                    workProject: work
                )
            }

        // Autocomplete suggestions
        var suggestions: [(abbr: String, domain: CCFDomain, rank: CCFRank)] = []
        var seenAbbr = Set<String>()
        for j in snapshot.journals where seenAbbr.insert(j.abbr).inserted {
            suggestions.append((j.abbr, j.domain, j.ccfRank))
        }
        for c in snapshot.conferences {
            if let dom = CCFDomain(rawValue: c.sub),
               let r = CCFRank(rawValue: c.rank.ccf ?? "N"),
               r != .N,
               seenAbbr.insert(c.title).inserted {
                suggestions.append((c.title, dom, r))
            }
        }
        self.allVenueSuggestions = suggestions.sorted { a, b in
            if a.domain == .SE && b.domain != .SE { return true }
            if a.domain != .SE && b.domain == .SE { return false }
            if a.rank != b.rank { return a.rank < b.rank }
            return a.abbr < b.abbr
        }

        // Apply filters (Domains, Ranks, Search Query)
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        func matchesFilter(_ item: TrackedDisplayItem, ignoreDomainRankForPersonal: Bool = false) -> Bool {
            if !ignoreDomainRankForPersonal {
                guard preferences.enabledDomains.contains(item.domain),
                      preferences.enabledRanks.contains(item.rank) else {
                    return false
                }
            }
            guard !query.isEmpty && !QuickCommandParser.isCommandInput(query) else { return true }
            return item.abbr.lowercased().contains(query) ||
                item.fullName.lowercased().contains(query) ||
                item.domain.shortName.lowercased().contains(query) ||
                item.domain.rawValue.lowercased() == query ||
                item.milestoneKind.label.lowercased().contains(query) ||
                (item.publisher?.lowercased().contains(query) ?? false)
        }

        let filteredConfs = sortWithSEPriority(allSubs.filter { matchesFilter($0) })
        let filteredNotifs = sortWithSEPriority(allNotifs.filter { matchesFilter($0) })
        let filteredSIs = sortWithSEPriority(allSIs.filter { matchesFilter($0) })
        let filteredRevs = allRevs.filter { matchesFilter($0, ignoreDomainRankForPersonal: true) }

        let filteredJournals = allJournals
            .filter { matchesFilter($0) }
            .sorted { a, b in
                let aWatched = isWatched(a)
                let bWatched = isWatched(b)
                if aWatched != bWatched { return aWatched }
                if preferences.prioritizeSE && (a.domain == .SE) != (b.domain == .SE) {
                    return a.domain == .SE
                }
                if !a.openSpecialIssues.isEmpty != !b.openSpecialIssues.isEmpty {
                    return !a.openSpecialIssues.isEmpty
                }
                if a.rank != b.rank { return a.rank < b.rank }
                return a.abbr < b.abbr
            }

        self.conferenceItems = filteredConfs
        self.notificationItems = filteredNotifs
        self.specialIssueItems = filteredSIs
        self.coreJournalItems = filteredJournals
        self.personalRevisionItems = filteredRevs

        // Overview combines: Personal Research Works with active deadlines + Watched active items + Urgent (< 21 days) items
        var overviewPool: [TrackedDisplayItem] = []
        var seenIDs = Set<String>()

        for rev in filteredRevs where rev.targetDate != nil && seenIDs.insert(rev.id).inserted {
            overviewPool.append(rev)
        }
        for item in (filteredConfs + filteredNotifs + filteredSIs) {
            let within21d = (item.targetDate?.timeIntervalSince(now) ?? .infinity) <= 21 * 86400
            if (isWatched(item) || within21d), seenIDs.insert(item.id).inserted {
                overviewPool.append(item)
            }
        }
        overviewPool.sort { a, b in
            let aPersonal = a.category == .personalRevision
            let bPersonal = b.category == .personalRevision
            if aPersonal != bPersonal { return aPersonal }
            let aWatch = isWatched(a)
            let bWatch = isWatched(b)
            if aWatch != bWatch { return aWatch }
            return (a.targetDate ?? .distantFuture) < (b.targetDate ?? .distantFuture)
        }
        self.overviewItems = Array(overviewPool.prefix(25))

        // Refresh pinnedItem if updated
        if let pinned = pinnedItem {
            let allCurrent = filteredRevs + filteredConfs + filteredNotifs + filteredSIs + filteredJournals
            if let refreshed = allCurrent.first(where: { $0.id == pinned.id }) {
                pinnedItem = refreshed
            }
        }
    }

    private func sortWithSEPriority(_ items: [TrackedDisplayItem]) -> [TrackedDisplayItem] {
        guard preferences.prioritizeSE else { return items }
        return items.sorted { a, b in
            let da = a.targetDate ?? .distantFuture
            let db = b.targetDate ?? .distantFuture
            // When two items fall within the same 48-hour window, boost SE domain or Watched items slightly
            if abs(da.timeIntervalSince(db)) < 48 * 3600 {
                let aSE = a.domain == .SE
                let bSE = b.domain == .SE
                if aSE != bSE { return aSE }
            }
            return da < db
        }
    }

    private func startTimers() {
        clockTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let tickNow = Date()
                // Tick every 1s when Active Sprint is running, otherwise refresh every 30s
                if self.activeSprint != nil {
                    self.now = tickNow
                    if Int(tickNow.timeIntervalSince1970) % 5 == 0 {
                        self.refreshSprintPDFStatus()
                    }
                    if Int(tickNow.timeIntervalSince1970) % 30 == 0 {
                        self.recomputeAll()
                    }
                } else if tickNow.timeIntervalSince(self.now) >= 30 {
                    self.recomputeAll()
                }
            }
        }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refreshRemoteFeeds(silent: true)
            }
        }
    }
}
