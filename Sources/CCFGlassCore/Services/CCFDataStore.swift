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
        case .revisions: return "在投 & 返修节点"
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
    @Published public var prefilledRevisionVenue: String = ""
    @Published public var prefilledRevisionDomain: CCFDomain = .SE
    @Published public var prefilledRevisionRank: CCFRank = .A
    @Published public var isShowingSettings: Bool = false
    @Published public var isShowingDomainPopover: Bool = false

    // Data & Preferences
    @Published public var preferences: UserPreferences {
        didSet {
            service.saveJSON(preferences, fileName: "user_preferences.json")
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
        self.revisionTasks = service.loadUserFile([CustomRevisionTask].self, fileName: "custom_revisions.json") ?? []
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

    /// 执行搜索框中的一句话快捷创建指令
    @discardableResult
    public func executeQuickCommandIfPresent() -> Bool {
        guard let cmd = liveQuickCommandPreview else { return false }
        let task = CustomRevisionTask(
            title: cmd.note.isEmpty ? "\(cmd.venueAbbr) \(cmd.stageLabel)" : cmd.note,
            venueAbbr: cmd.venueAbbr,
            domain: cmd.domain,
            rank: cmd.rank,
            stageLabel: cmd.stageLabel,
            deadline: cmd.deadline,
            notes: cmd.note
        )
        searchText = ""
        addRevisionTask(task)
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
        revisionTasks.append(task)
        expandedSections.insert(.revisions)
        showToast("已添加返修/投稿监控：\(task.venueAbbr)")
        Task { await scheduleSystemNotifications() }
    }

    public func toggleRevisionCompleted(_ id: String) {
        guard let idx = revisionTasks.firstIndex(where: { $0.id == id }) else { return }
        revisionTasks[idx].isCompleted.toggle()
        if pinnedItem?.revisionTask?.id == id {
            pinnedItem = nil
        }
    }

    public func deleteRevisionTask(_ id: String) {
        revisionTasks.removeAll { $0.id == id }
        if pinnedItem?.revisionTask?.id == id {
            pinnedItem = nil
        }
        showToast("已移除该返修节点")
    }

    public func openQuickAddRevision(for item: TrackedDisplayItem? = nil) {
        if let item {
            prefilledRevisionVenue = item.abbr
            prefilledRevisionDomain = item.domain
            prefilledRevisionRank = item.rank
        } else {
            prefilledRevisionVenue = "TOSEM"
            prefilledRevisionDomain = .SE
            prefilledRevisionRank = .A
        }
        isExpanded = true
        isShowingSettings = false
        isShowingAddRevision = true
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

        // Build Personal Revision items
        let allRevs: [TrackedDisplayItem] = revisionTasks
            .filter { !$0.isCompleted }
            .sorted { $0.deadline < $1.deadline }
            .map { task in
                TrackedDisplayItem(
                    id: "rev-\(task.id)",
                    watchKey: "rev:\(task.id)",
                    category: .personalRevision,
                    abbr: task.venueAbbr,
                    fullName: task.title,
                    yearLabel: nil,
                    domain: task.domain,
                    rank: task.rank,
                    coreRank: nil,
                    thcplRank: nil,
                    milestoneKind: .personalRevision,
                    roundComment: task.stageLabel,
                    targetDate: task.deadline,
                    rawTimezone: TimeZone.current.identifier,
                    place: nil,
                    dateRangeText: nil,
                    link: task.portalURL ?? "https://ccfddl.com/",
                    cfpLink: task.portalURL,
                    publisher: nil,
                    journalFirstNote: task.notes.isEmpty ? nil : task.notes,
                    cycleNote: task.stageLabel,
                    isExtended: false,
                    stages: [],
                    acceptanceHistory: [],
                    openSpecialIssues: [],
                    revisionTask: task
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

        // Overview combines: Personal Revisions + Watched active items + Urgent (< 21 days) items
        var overviewPool: [TrackedDisplayItem] = []
        var seenIDs = Set<String>()

        for rev in filteredRevs where seenIDs.insert(rev.id).inserted {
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
