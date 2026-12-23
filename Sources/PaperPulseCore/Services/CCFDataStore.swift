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
    @Published public var showAllItemsInSections: Set<SidebarSection> = []
    @Published public var showArchivedWorks: Bool = false
    @Published public var hoveredItem: TrackedDisplayItem?
    @Published public var pinnedItem: TrackedDisplayItem?
    @Published public var searchText: String = ""
    @Published public var isShowingAddRevision: Bool = false
    @Published public var editingWorkIDForNewEvent: String?
    @Published public var editingExistingWorkMetadataID: String?
    @Published public var prefilledRevisionVenue: String = ""
    @Published public var prefilledRevisionDomain: CCFDomain = .DS
    @Published public var prefilledRevisionRank: CCFRank = .A
    @Published public var prefilledTargetDeadline: Date?
    @Published public var prefilledEventDate: Date?
    @Published public var isShowingSettings: Bool = false
    @Published public var isShowingDomainPopover: Bool = false
    @Published public var isShowingCalendarView: Bool = false
    @Published public var calendarScope: CalendarScopeFilter = .all
    @Published public var calendarYear: Int = CalendarDayKey(date: Date()).year
    @Published public var calendarMonth: Int = CalendarDayKey(date: Date()).month
    @Published public var selectedCalendarDay: CalendarDayKey = CalendarDayKey(date: Date())
    @Published public var calendarSlideDirection: Int = 1

    // Data & Preferences
    @Published public var preferences: UserPreferences {
        didSet {
            let filterChanged =
                oldValue.enabledDomains != preferences.enabledDomains ||
                oldValue.enabledRanks != preferences.enabledRanks ||
                oldValue.watchedVenueKeys != preferences.watchedVenueKeys

            let onlyOpacityChanged =
                !filterChanged &&
                oldValue.glassDarkness != preferences.glassDarkness &&
                oldValue.windowPinMode == preferences.windowPinMode &&
                oldValue.edgeDockSide == preferences.edgeDockSide &&
                oldValue.autoHideWhenDocked == preferences.autoHideWhenDocked &&
                oldValue.presentationPrivacyMode == preferences.presentationPrivacyMode &&
                oldValue.launchAtLogin == preferences.launchAtLogin &&
                oldValue.reminderLeadDays == preferences.reminderLeadDays

            if onlyOpacityChanged {
                scheduleDebouncedPreferencesSave()
            } else {
                preferencesSaveTask?.cancel()
                service.saveJSON(preferences, fileName: "user_preferences.json")
            }

            if filterChanged {
                recomputeAll()
            }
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
    @Published public private(set) var canUndoDelete: Bool = false

    // Dynamic Motion Event Tokens (Celebration Foil Confetti & Sprint Rim Ignition)
    @Published public private(set) var celebrationBurstToken: Int = 0
    @Published public private(set) var sprintIgnitionToken: Int = 0
    @Published public private(set) var sprintIgnitionIsAllClear: Bool = false

    // Filtered Display Lists
    @Published public private(set) var overviewItems: [TrackedDisplayItem] = []
    @Published public private(set) var notificationItems: [TrackedDisplayItem] = []
    @Published public private(set) var conferenceItems: [TrackedDisplayItem] = []
    @Published public private(set) var specialIssueItems: [TrackedDisplayItem] = []
    @Published public private(set) var coreJournalItems: [TrackedDisplayItem] = []
    @Published public private(set) var personalRevisionItems: [TrackedDisplayItem] = []
    @Published public private(set) var archivedWorkItems: [TrackedDisplayItem] = []
    @Published public private(set) var allVenueSuggestions: [(abbr: String, domain: CCFDomain, rank: CCFRank)] = []

    // Unfiltered Master Pools (ensuring Relay, Sprint, Calendar Export, Notifications, & Deadline Prefill never break under search/filter)
    private var unfilteredConferences: [TrackedDisplayItem] = []
    private var unfilteredNotifications: [TrackedDisplayItem] = []
    private var unfilteredSpecialIssues: [TrackedDisplayItem] = []
    private var unfilteredJournals: [TrackedDisplayItem] = []
    private var unfilteredActiveWorks: [TrackedDisplayItem] = []
    private var unfilteredArchivedWorks: [TrackedDisplayItem] = []

    private let service: CCFDataService
    public let launchAtLoginService: LaunchAtLoginService
    private var snapshot: CCFLoadedSnapshot
    private var clockTimer: Timer?
    private var refreshTimer: Timer?
    private var preferencesSaveTask: Task<Void, Never>?
    private var undoExpiryTask: Task<Void, Never>?
    private var deletedWorksUndoSnapshot: [ResearchWorkProject]?
    private var deletedPinnedWorkID: String?
    private var deletedActiveSprintSnapshot: ActiveSprintConfig?

    private struct SyncStatusRecord: Codable {
        var lastSyncDate: Date
    }

    public init(
        service: CCFDataService = CCFDataService(),
        launchAtLoginService: LaunchAtLoginService = LaunchAtLoginService(),
        enableBackgroundNetworking: Bool = true
    ) {
        self.service = service
        self.launchAtLoginService = launchAtLoginService
        self.snapshot = service.loadInitialSnapshot()
        let loadedPrefs = service.loadUserFile(UserPreferences.self, fileName: "user_preferences.json") ?? UserPreferences()
        self.preferences = loadedPrefs
        service.saveJSON(loadedPrefs, fileName: "user_preferences.json")

        let loadedLegacy = service.loadUserFile([CustomRevisionTask].self, fileName: "custom_revisions.json") ?? []
        if let savedWorks = service.loadUserFile([ResearchWorkProject].self, fileName: "research_works.json") {
            self.researchWorks = savedWorks
            self.revisionTasks = []
        } else if !loadedLegacy.isEmpty {
            let migrated = loadedLegacy.map { ResearchWorkProject.migrate(from: $0) }
            self.researchWorks = migrated
            self.revisionTasks = []
            service.saveJSON(migrated, fileName: "research_works.json")
            try? FileManager.default.removeItem(
                at: service.storageDirectory.appendingPathComponent("custom_revisions.json")
            )
        } else {
            self.researchWorks = []
            self.revisionTasks = []
        }

        // Clean any legacy first-launch spurious EMSE diff spam if unread & from old index-based IDs
        let loadedDiffs = service.loadUserFile([FeedDiffNotice].self, fileName: "feed_diffs.json") ?? []
        self.diffNotices = loadedDiffs
        self.activeSprint = service.loadUserFile(ActiveSprintConfig.self, fileName: "active_sprint.json")
        self.lastSyncDate = service.loadUserFile(SyncStatusRecord.self, fileName: "sync_status.json")?.lastSyncDate

        refreshSprintPDFStatus()
        recomputeAll()
        startTimers(enableBackgroundNetworking: enableBackgroundNetworking)

        if enableBackgroundNetworking {
            Task {
                await refreshRemoteFeeds(silent: true)
            }
        }
    }

    public func invalidateTimers() {
        clockTimer?.invalidate()
        clockTimer = nil
        refreshTimer?.invalidate()
        refreshTimer = nil
        preferencesSaveTask?.cancel()
        undoExpiryTask?.cancel()
    }

    private func scheduleDebouncedPreferencesSave() {
        preferencesSaveTask?.cancel()
        let snapPrefs = preferences
        preferencesSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled, let self else { return }
            self.service.saveJSON(snapPrefs, fileName: "user_preferences.json")
        }
    }

    public var inspectedItem: TrackedDisplayItem? {
        pinnedItem ?? hoveredItem
    }

    public var unreadDiffCount: Int {
        diffNotices.filter { !$0.isRead }.count
    }

    public var archivedWorkCount: Int {
        researchWorks.filter(\.isArchived).count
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

    /// 供系统本地通知与一键导出关注 .ics 使用的全量未过滤、无重复目标集合
    public var allWatchedAndPersonalTargets: [TrackedDisplayItem] {
        var result: [TrackedDisplayItem] = []
        var seenIDs = Set<String>()
        let masterPool = unfilteredActiveWorks + unfilteredConferences + unfilteredNotifications + unfilteredSpecialIssues
        for item in masterPool where item.targetDate != nil {
            if item.category == .personalRevision || isWatched(item) {
                if seenIDs.insert(item.id).inserted {
                    result.append(item)
                }
            }
        }
        return result.sorted { ($0.targetDate ?? .distantFuture) < ($1.targetDate ?? .distantFuture) }
    }

    /// 是否应当隐藏敏感个人投稿标题（手动开启组会隐私模式，或系统正处于镜像投屏状态）
    public var isPrivacyMaskActive: Bool {
        preferences.presentationPrivacyMode || isScreenMirrored
    }

    public func maskedWorkTitle(_ rawTitle: String) -> String {
        isPrivacyMaskActive ? "在投稿件" : rawTitle
    }

    public func updateScreenMirroringState(_ mirrored: Bool) {
        if isScreenMirrored != mirrored {
            isScreenMirrored = mirrored
        }
    }

    /// 判断某条目是否正处于激活冲刺舱状态（优先精确匹配 targetItemID，避免同会议多轮次/放榜项串台）
    public func isSprinting(_ item: TrackedDisplayItem) -> Bool {
        guard let sprint = activeSprint else { return false }
        if let targetID = sprint.targetItemID {
            return item.id == targetID
        }
        return activeSprintItem?.id == item.id
    }

    /// 当前正在冲刺的目标条目（在未过滤全量池中查找，不受搜索词影响）
    public var activeSprintItem: TrackedDisplayItem? {
        guard let sprint = activeSprint else { return nil }
        let masterPool = unfilteredActiveWorks + unfilteredConferences + unfilteredNotifications + unfilteredSpecialIssues
        if let targetID = sprint.targetItemID,
           let exact = masterPool.first(where: { $0.id == targetID }) {
            return exact
        }
        return masterPool
            .filter { $0.watchKey == sprint.targetWatchKey || $0.id == sprint.targetWatchKey }
            .sorted { ($0.targetDate ?? .distantFuture) < ($1.targetDate ?? .distantFuture) }
            .first
    }

    /// 收起态窄胶囊顶部环形表盘所聚焦的首要目标（优先 Active Sprint，其次最近关注或紧急项）
    public var primaryAmbientTarget: TrackedDisplayItem? {
        if let sprintItem = activeSprintItem, sprintItem.targetDate != nil {
            return sprintItem
        }
        return overviewItems.first(where: { $0.targetDate != nil })
            ?? conferenceItems.first(where: { $0.targetDate != nil })
            ?? unfilteredConferences.first(where: { $0.targetDate != nil })
    }

    /// 搜索框实时解析出的快捷指令预览
    public var liveQuickCommandPreview: ParsedQuickCommand? {
        QuickCommandParser.parse(searchText, venueCatalog: allVenueSuggestions, now: now)
    }

    /// 执行搜索框中的一句话快捷创建指令（支持新建科研工作，或当同刊在研工作已存在且未填新标题时自动追加新阶段节点）
    @discardableResult
    public func executeQuickCommandIfPresent() -> Bool {
        guard let cmd = liveQuickCommandPreview else { return false }

        if cmd.note.isEmpty,
           let existingSameVenue = researchWorks.first(where: {
               !$0.isArchived && $0.currentVenueAbbr.caseInsensitiveCompare(cmd.venueAbbr) == .orderedSame
           }) {
            appendJourneyEvent(
                toWorkID: existingSameVenue.id,
                kind: cmd.eventKind,
                eventDate: Date(),
                venueAbbr: cmd.venueAbbr,
                domain: cmd.domain,
                rank: cmd.rank,
                note: cmd.stageLabel,
                nextDeadline: cmd.deadline
            )
        } else {
            let workTitle = cmd.note.isEmpty ? "\(cmd.venueAbbr) 在研工作" : cmd.note
            createResearchWork(
                title: workTitle,
                venueAbbr: cmd.venueAbbr,
                domain: cmd.domain,
                rank: cmd.rank,
                initialKind: cmd.eventKind,
                eventDate: Date(),
                manuscriptID: nil,
                reviewScores: nil,
                note: cmd.stageLabel,
                nextDeadline: cmd.deadline
            )
        }
        searchText = ""
        recomputeAll()
        return true
    }

    // MARK: - Sprint / Crunch HUD Actions

    public func toggleActiveSprint(for item: TrackedDisplayItem) {
        if isSprinting(item) {
            activeSprint = nil
            showToast("已退出冲刺模式")
        } else {
            let title = "\(item.abbr)\(item.yearLabel.map { " \($0)" } ?? "")"
            activeSprint = ActiveSprintConfig(
                targetWatchKey: item.watchKey,
                targetItemID: item.id,
                targetDisplayTitle: title
            )
            if !isWatched(item) && item.category != .personalRevision {
                preferences.watchedVenueKeys.insert(item.watchKey)
            }
            sprintIgnitionIsAllClear = false
            sprintIgnitionToken &+= 1
            showToast("🔥 已开启 \(title) 截稿冲刺舱")
        }
    }

    public func toggleSprintChecklistItem(_ id: String) {
        guard var sprint = activeSprint,
              let idx = sprint.checklist.firstIndex(where: { $0.id == id }) else { return }
        let wasAllDone = sprint.completedCount == sprint.checklist.count
        sprint.checklist[idx].isDone.toggle()
        activeSprint = sprint
        if !wasAllDone && sprint.completedCount == sprint.checklist.count {
            sprintIgnitionIsAllClear = true
            sprintIgnitionToken &+= 1
            showToast("✨ 冲刺自检 \(sprint.checklist.count)/\(sprint.checklist.count) 全部就绪，祝顺利中稿！")
        }
    }

    public func triggerCelebrationBurst() {
        guard preferences.enableDynamicEffects else { return }
        celebrationBurstToken &+= 1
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

    /// 计算某会议放榜后的 Plan B 无缝转投接力推荐（使用全量未过滤池，避免搜索或单等级过滤时接力链断裂）
    public func relayRecommendations(for item: TrackedDisplayItem) -> (anchorLabel: String, relays: [RelayRecommendation]) {
        ResubmissionRelayEngine.recommendRelayTargets(
            for: item,
            conferencePool: unfilteredConferences,
            specialIssuePool: unfilteredSpecialIssues,
            journalPool: unfilteredJournals
        )
    }

    public func jumpToRelayTarget(_ relay: RelayRecommendation) {
        _ = focusDisplayItem(byID: relay.targetItemID)
    }

    @discardableResult
    public func focusDisplayItem(byID id: String) -> TrackedDisplayItem? {
        guard let match = resolveDisplayItem(byID: id) else { return nil }
        pinnedItem = match
        hoveredItem = match
        return match
    }

    /// 检测目标条目未来截止日 ±5 天内是否与其他已关注会议/特刊或在研个人投稿撞期
    public func deadlineCollisions(for item: TrackedDisplayItem) -> [DeadlineCollisionAlert] {
        WorkspaceBackupAndCollisionEngine.detectCollisions(
            for: item,
            candidates: allWatchedAndPersonalTargets,
            now: now
        )
    }

    /// 数据源同步新鲜度状态文案（供底部工具栏展示与悬浮提示）
    public var syncStatusLabel: String {
        if isSyncing { return "同步中..." }
        guard let last = lastSyncDate else { return "离线库就绪" }
        if now.timeIntervalSince(last) < 90 {
            return "刚刚同步"
        }
        let fmt = DateFormatter()
        if Calendar.current.isDateInToday(last) {
            fmt.dateFormat = "HH:mm 已同步"
        } else {
            fmt.dateFormat = "MM-dd 已同步"
        }
        return fmt.string(from: last)
    }

    /// 当前是否处于非默认搜索词或学科/等级子集过滤状态（供空列表一键恢复）
    public var hasCustomFilterOrSearch: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        preferences.enabledDomains.count < CCFDomain.allCases.count ||
        preferences.enabledRanks.count < CCFRank.standardTiers.count
    }

    public func resetAllFiltersAndSearch() {
        searchText = ""
        preferences.enabledDomains = Set(CCFDomain.allCases)
        preferences.enabledRanks = Set(CCFRank.standardTiers)
        recomputeAll()
        showToast("已重置全部搜索与学科/等级筛选")
    }

    /// 供 macOS 顶部状态栏展示的最近重点关注项
    public var menuBarSummaryText: String {
        if let sprint = activeSprintItem, let date = sprint.targetDate {
            let shortCD = DeadlineTimeEngine.formatCompactCountdown(to: date, from: now)
            return "🔥 \(sprint.abbr) · \(shortCD)"
        }
        if let top = overviewItems.first, let date = top.targetDate {
            let shortCD = DeadlineTimeEngine.formatCompactCountdown(to: date, from: now)
            return "\(top.abbr) · \(shortCD)"
        }
        if let topConf = conferenceItems.first, let date = topConf.targetDate {
            let shortCD = DeadlineTimeEngine.formatCompactCountdown(to: date, from: now)
            return "\(topConf.abbr) · \(shortCD)"
        }
        return "PaperPulse"
    }

    // MARK: - User Actions (100% Domain-Neutral Across All 10 CCF Categories)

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
        if preferences.enabledRanks.count == 3 {
            preferences.enabledRanks = [rank]
        } else if preferences.enabledRanks.contains(rank) {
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

    /// 聚焦任意指定的单个 CCF 学科方向（对全部 10 大学科完全平等支持）
    public func focusOnlyDomain(_ domain: CCFDomain) {
        preferences.enabledDomains = [domain]
        showToast("已单独聚焦「\(domain.rawValue) \(domain.shortName)」")
    }

    /// 反选当前学科方向集合（若当前为全选，则保留列表首个方向以便快速单选切换）
    public func invertDomainSelection() {
        let allSet = Set(CCFDomain.allCases)
        let inverted = allSet.subtracting(preferences.enabledDomains)
        if inverted.isEmpty {
            if let first = CCFDomain.allCases.first {
                preferences.enabledDomains = [first]
                showToast("已切换至单学科筛选（点击任意学科可自由组合）")
            }
        } else {
            preferences.enabledDomains = inverted
            showToast("已反选为 \(inverted.count) 个 CCF 学科方向")
        }
    }

    /// 动态生成无学科偏见的表单快捷预设芯片（优先用户已关注刊物 + 当前已启用各学科代表性 CCF-A 顶会/顶刊）
    public var dynamicNeutralVenuePresets: [String] {
        var result: [String] = []
        var seen = Set<String>()

        // 1. User's own watched venues first
        let watchedPool = unfilteredConferences + unfilteredJournals
        for item in watchedPool where isWatched(item) {
            if seen.insert(item.abbr.uppercased()).inserted {
                result.append(item.abbr)
            }
            if result.count >= 5 { break }
        }

        // 2. Representative CCF-A flagship from each enabled domain in official CCF 1-10 order
        for dom in CCFDomain.allCases where preferences.enabledDomains.contains(dom) {
            let rep = dom.representativeVenueAbbr
            if seen.insert(rep.uppercased()).inserted {
                result.append(rep)
            }
            if result.count >= 10 { break }
        }
        return result
    }

    public func addRevisionTask(_ task: CustomRevisionTask) {
        let migrated = ResearchWorkProject.migrate(from: task)
        researchWorks.insert(migrated, at: 0)
        expandedSections.insert(.revisions)
        showToast("已创建科研工作历程：\(task.venueAbbr)")
        Task { await scheduleSystemNotifications() }
    }

    // MARK: - Research Work & Submission Journey Lifecycle Management

    /// 查找某个会议或特刊在当前库中的真实最近截稿时间，供新建/转投工作时自动预填
    public func suggestedDeadline(forVenueAbbr abbr: String) -> Date? {
        let clean = abbr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        if let conf = unfilteredConferences.first(where: { $0.abbr.caseInsensitiveCompare(clean) == .orderedSame }),
           let ddl = conf.targetDate {
            return ddl
        }
        if let si = unfilteredSpecialIssues.first(where: { $0.abbr.caseInsensitiveCompare(clean) == .orderedSame }),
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
        if let item = unfilteredActiveWorks.first(where: { $0.workProject?.id == work.id }) {
            pinnedItem = item
        }
        if initialKind == .accepted {
            triggerCelebrationBurst()
            showToast("🎉 恭喜录用！已建立工作档案：\(maskedWorkTitle(title))")
        } else {
            showToast("✍️ 已建立工作档案：\(maskedWorkTitle(title))")
        }
        Task { await scheduleSystemNotifications() }
        return work
    }

    public func appendJourneyEvent(
        toWorkID workID: String,
        kind: SubmissionEventKind,
        eventDate: Date = Date(),
        venueAbbr: String,
        domain: CCFDomain? = nil,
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
        if let domain {
            updated.domain = domain
        } else if let matched = allVenueSuggestions.first(where: { $0.abbr.caseInsensitiveCompare(venueAbbr) == .orderedSame }) {
            updated.domain = matched.domain
        }

        if let nextDeadline {
            updated.nextDeadline = nextDeadline
        } else if !kind.expectsFollowUpDeadline {
            updated.nextDeadline = nil
        }

        researchWorks[idx] = updated
        if let refreshedItem = unfilteredActiveWorks.first(where: { $0.workProject?.id == workID }) {
            pinnedItem = refreshedItem
        }
        if kind == .accepted {
            triggerCelebrationBurst()
        }
        let toastMsg = kind == .accepted
            ? "🎉 恭喜录用！已记入《\(maskedWorkTitle(updated.title))》历程"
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
        let prevWorks = researchWorks
        let prevPinnedWorkID = pinnedItem?.workProject?.id
        updated.events.removeAll { $0.id == eventID }
        if let latest = updated.latestEvent {
            updated.currentVenueAbbr = latest.venueAbbr
            updated.currentRank = latest.rank
            if let matched = allVenueSuggestions.first(where: { $0.abbr.caseInsensitiveCompare(latest.venueAbbr) == .orderedSame }) {
                updated.domain = matched.domain
            }
        }
        researchWorks[idx] = updated
        if let refreshedItem = (unfilteredActiveWorks + unfilteredArchivedWorks).first(where: { $0.workProject?.id == workID }) {
            pinnedItem = refreshedItem
        }
        armUndoSnapshot(
            previousWorks: prevWorks,
            previousPinnedWorkID: prevPinnedWorkID,
            message: "已移除一条投稿节点"
        )
        Task { await scheduleSystemNotifications() }
    }

    public func toggleWorkArchived(_ workID: String) {
        guard let idx = researchWorks.firstIndex(where: { $0.id == workID }) else { return }
        researchWorks[idx].isArchived.toggle()
        let nowArchived = researchWorks[idx].isArchived
        let workTitle = researchWorks[idx].title
        if nowArchived {
            if activeSprint?.targetWatchKey == "work:\(workID)" || activeSprint?.targetItemID == "work-\(workID)" {
                activeSprint = nil
            }
            if !showArchivedWorks && pinnedItem?.workProject?.id == workID {
                pinnedItem = nil
            }
        } else if let restored = unfilteredActiveWorks.first(where: { $0.workProject?.id == workID }) {
            pinnedItem = restored
        }
        showToast(nowArchived ? "已归档《\(maskedWorkTitle(workTitle))》" : "已恢复《\(maskedWorkTitle(workTitle))》至在研列表")
        Task { await scheduleSystemNotifications() }
    }

    public func deleteResearchWork(_ workID: String) {
        guard let target = researchWorks.first(where: { $0.id == workID }) else { return }
        let prevWorks = researchWorks
        let prevPinnedWorkID = pinnedItem?.workProject?.id
        var clearedSprintSnapshot: ActiveSprintConfig?
        if activeSprint?.targetWatchKey == "work:\(workID)" || activeSprint?.targetItemID == "work-\(workID)" {
            clearedSprintSnapshot = activeSprint
            activeSprint = nil
        }
        researchWorks.removeAll { $0.id == workID }
        if pinnedItem?.workProject?.id == workID {
            pinnedItem = nil
        }
        armUndoSnapshot(
            previousWorks: prevWorks,
            previousPinnedWorkID: prevPinnedWorkID,
            previousActiveSprint: clearedSprintSnapshot,
            message: "已删除《\(maskedWorkTitle(target.title))》"
        )
        Task { await scheduleSystemNotifications() }
    }

    @discardableResult
    public func undoLastDelete() -> Bool {
        guard canUndoDelete, let snapshotWorks = deletedWorksUndoSnapshot else { return false }
        let restorePinID = deletedPinnedWorkID
        let restoreSprint = deletedActiveSprintSnapshot
        undoExpiryTask?.cancel()
        canUndoDelete = false
        deletedWorksUndoSnapshot = nil
        deletedPinnedWorkID = nil
        deletedActiveSprintSnapshot = nil

        researchWorks = snapshotWorks
        if activeSprint == nil, let restoreSprint {
            activeSprint = restoreSprint
        }
        if let pinID = restorePinID,
           let restored = (unfilteredActiveWorks + unfilteredArchivedWorks).first(where: { $0.workProject?.id == pinID }) {
            pinnedItem = restored
        }
        showToast("↩ 已恢复刚删除的科研记录")
        Task { await scheduleSystemNotifications() }
        return true
    }

    public func openEditWorkMetadata(workID: String) {
        guard let work = researchWorks.first(where: { $0.id == workID }) else { return }
        editingExistingWorkMetadataID = work.id
        editingWorkIDForNewEvent = nil
        prefilledRevisionVenue = work.currentVenueAbbr
        prefilledRevisionDomain = work.domain
        prefilledRevisionRank = work.currentRank
        prefilledTargetDeadline = work.nextDeadline
        prefilledEventDate = nil
        isExpanded = true
        isShowingDomainPopover = false
        isShowingSettings = false
        isShowingAddRevision = true
    }

    public func updateResearchWorkMetadata(
        workID: String,
        title: String,
        venueAbbr: String,
        domain: CCFDomain,
        rank: CCFRank,
        nextDeadline: Date?
    ) {
        guard let idx = researchWorks.firstIndex(where: { $0.id == workID }) else { return }
        var updated = researchWorks[idx]
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanVenue = venueAbbr.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanTitle.isEmpty {
            updated.title = cleanTitle
        }
        if !cleanVenue.isEmpty {
            updated.currentVenueAbbr = cleanVenue
        }
        updated.domain = domain
        updated.currentRank = rank
        updated.nextDeadline = nextDeadline
        if updated.events.count == 1 && updated.events[0].kind == .drafting && !cleanVenue.isEmpty {
            updated.events[0].venueAbbr = cleanVenue
            updated.events[0].rank = rank
        }
        researchWorks[idx] = updated
        if let refreshed = (unfilteredActiveWorks + unfilteredArchivedWorks).first(where: { $0.workProject?.id == workID }) {
            pinnedItem = refreshed
        }
        showToast("已更新《\(maskedWorkTitle(updated.title))》工作信息")
        Task { await scheduleSystemNotifications() }
    }

    @discardableResult
    public func setLaunchAtLogin(_ enabled: Bool, showFeedback: Bool = true) -> Bool {
        do {
            try launchAtLoginService.setEnabled(enabled)
            preferences.launchAtLogin = enabled
            if showFeedback {
                showToast(enabled ? "🚀 已开启开机自动启动" : "已关闭开机自动启动")
            }
            return true
        } catch {
            preferences.launchAtLogin = launchAtLoginService.isCurrentlyRegistered()
            if showFeedback {
                showToast(error.localizedDescription)
            }
            return false
        }
    }

    public func reconcileLaunchAtLoginOnStartup() {
        if preferences.launchAtLogin {
            _ = launchAtLoginService.reconcileOnStartup(preferenceEnabled: true)
        } else if launchAtLoginService.isCurrentlyRegistered() {
            preferences.launchAtLogin = true
        }
    }

    public func exportPortableBackupData() throws -> Data {
        try WorkspaceBackupAndCollisionEngine.exportBackupJSON(
            preferences: preferences,
            researchWorks: researchWorks,
            now: now
        )
    }

    @discardableResult
    public func importPortableBackupData(_ data: Data) throws -> (importedWorks: Int, importedWatches: Int) {
        let merged = try WorkspaceBackupAndCollisionEngine.importBackupJSON(
            data: data,
            existingPreferences: preferences,
            existingWorks: researchWorks
        )
        preferences = merged.mergedPreferences
        researchWorks = merged.mergedWorks
        recomputeAll()
        showToast("✅ 已恢复 \(merged.importedWorkCount) 项科研工作与 \(merged.importedWatchCount) 项新关注")
        Task { await scheduleSystemNotifications() }
        return (merged.importedWorkCount, merged.importedWatchCount)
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
        Task { await scheduleSystemNotifications() }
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
        Task { await scheduleSystemNotifications() }
    }

    /// 打开新建科研工作 或 为现有工作记录新投稿进展的玻璃面板（默认预填完全中立：优先最近关注或即将截稿的启用学科会议；亦支持从日历某日直接预填日期）
    public func openQuickAddRevision(
        for item: TrackedDisplayItem? = nil,
        appendToWorkID: String? = nil,
        overrideEventDate: Date? = nil
    ) {
        editingExistingWorkMetadataID = nil
        editingWorkIDForNewEvent = appendToWorkID
        prefilledEventDate = overrideEventDate
        if let workID = appendToWorkID,
           let work = researchWorks.first(where: { $0.id == workID }) {
            prefilledRevisionVenue = item?.abbr ?? work.currentVenueAbbr
            prefilledRevisionDomain = item?.domain ?? work.domain
            prefilledRevisionRank = item?.rank ?? work.currentRank
            prefilledTargetDeadline = item?.targetDate ?? overrideEventDate
        } else if let item {
            if let work = item.workProject {
                editingWorkIDForNewEvent = work.id
                prefilledRevisionVenue = work.currentVenueAbbr
                prefilledRevisionDomain = work.domain
                prefilledRevisionRank = work.currentRank
                prefilledTargetDeadline = overrideEventDate ?? work.nextDeadline
            } else {
                prefilledRevisionVenue = item.abbr
                prefilledRevisionDomain = item.domain
                prefilledRevisionRank = item.rank
                prefilledTargetDeadline = item.targetDate ?? overrideEventDate
            }
        } else if let nearestWatchedOrUpcoming = overviewItems.first(where: { $0.category != .personalRevision })
                    ?? conferenceItems.first(where: { $0.rank == .A })
                    ?? conferenceItems.first {
            prefilledRevisionVenue = nearestWatchedOrUpcoming.abbr
            prefilledRevisionDomain = nearestWatchedOrUpcoming.domain
            prefilledRevisionRank = nearestWatchedOrUpcoming.rank
            prefilledTargetDeadline = overrideEventDate ?? nearestWatchedOrUpcoming.targetDate
        } else {
            let fallbackDomain = CCFDomain.allCases.first(where: { preferences.enabledDomains.contains($0) }) ?? .DS
            let rep = fallbackDomain.representativeVenueAbbr
            prefilledRevisionVenue = rep
            prefilledRevisionDomain = fallbackDomain
            prefilledRevisionRank = .A
            prefilledTargetDeadline = overrideEventDate ?? suggestedDeadline(forVenueAbbr: rep)
        }
        isExpanded = true
        isShowingDomainPopover = false
        isShowingSettings = false
        isShowingAddRevision = true
    }

    // MARK: - Academic Pulse Calendar State & Linkage

    public func currentCalendarSnapshot(timeZone: TimeZone = .current) -> CalendarViewSnapshot {
        AcademicCalendarEngine.buildSnapshot(
            year: calendarYear,
            month: calendarMonth,
            selectedDay: selectedCalendarDay,
            scope: calendarScope,
            watchedVenueKeys: preferences.watchedVenueKeys,
            conferences: unfilteredConferences,
            notifications: unfilteredNotifications,
            specialIssues: unfilteredSpecialIssues,
            fallbackOverviewItems: overviewItems,
            researchWorks: researchWorks,
            now: now,
            timeZone: timeZone
        )
    }

    public func resolveDisplayItem(byID id: String?) -> TrackedDisplayItem? {
        guard let id, !id.isEmpty else { return nil }
        let masterPool = unfilteredActiveWorks
            + unfilteredArchivedWorks
            + unfilteredConferences
            + unfilteredNotifications
            + unfilteredSpecialIssues
            + unfilteredJournals
        return masterPool.first(where: { $0.id == id })
    }

    public func openCalendarView(
        scope: CalendarScopeFilter? = nil,
        focusDate: Date? = nil,
        pinLinkedItem: TrackedDisplayItem? = nil
    ) {
        if let scope {
            calendarScope = scope
        }
        isExpanded = true
        isShowingDomainPopover = false
        isShowingSettings = false
        isShowingAddRevision = false
        isShowingCalendarView = true

        if let focusDate {
            let key = CalendarDayKey(date: focusDate)
            calendarYear = key.year
            calendarMonth = key.month
            selectedCalendarDay = key
        } else {
            autoFocusNearestCalendarEntryIfMonthEmpty()
        }

        if let pinLinkedItem {
            pinnedItem = pinLinkedItem
        }
    }

    public func closeCalendarView() {
        isShowingCalendarView = false
    }

    public func toggleCalendarView() {
        if isShowingCalendarView {
            closeCalendarView()
        } else {
            openCalendarView()
        }
    }

    public func setCalendarScope(_ scope: CalendarScopeFilter) {
        calendarScope = scope
        autoFocusNearestCalendarEntryIfMonthEmpty()
    }

    public func stepCalendarMonth(_ delta: Int) {
        calendarSlideDirection = delta >= 0 ? 1 : -1
        let nextYM = AcademicCalendarEngine.stepMonth(year: calendarYear, month: calendarMonth, delta: delta)
        calendarYear = nextYM.year
        calendarMonth = nextYM.month

        let today = CalendarDayKey(date: now)
        if today.year == nextYM.year && today.month == nextYM.month {
            selectedCalendarDay = today
        } else {
            let snap = currentCalendarSnapshot()
            if let firstEntry = snap.monthEntries.first {
                selectedCalendarDay = firstEntry.dayKey
            } else {
                selectedCalendarDay = CalendarDayKey(year: nextYM.year, month: nextYM.month, day: 1)
            }
        }
    }

    public func jumpCalendarToToday() {
        let today = CalendarDayKey(date: now)
        if today.year != calendarYear || today.month != calendarMonth {
            let targetIndex = today.year * 12 + today.month
            let currentIndex = calendarYear * 12 + calendarMonth
            calendarSlideDirection = targetIndex >= currentIndex ? 1 : -1
        }
        calendarYear = today.year
        calendarMonth = today.month
        selectedCalendarDay = today
    }

    /// 键盘 ↑ / ↓ 快速遍历当前展开列表或当前月历议程，并实时驱动右侧悬浮详情卡
    @discardableResult
    public func moveKeyboardSelection(delta: Int, journalSubTab: Int = 0) -> TrackedDisplayItem? {
        guard delta != 0 else { return inspectedItem }
        if isShowingCalendarView {
            let entries = currentCalendarSnapshot().monthEntries
            let navigable = entries.compactMap { entry -> (entry: CalendarEventEntry, item: TrackedDisplayItem)? in
                guard let resolved = resolveDisplayItem(byID: entry.linkedDisplayItemID) else { return nil }
                return (entry, resolved)
            }
            guard !navigable.isEmpty else { return nil }
            let currentID = inspectedItem?.id
            let nextIndex: Int
            if let curIdx = navigable.firstIndex(where: { $0.item.id == currentID && $0.entry.dayKey == selectedCalendarDay })
                ?? navigable.firstIndex(where: { $0.item.id == currentID }) {
                nextIndex = (curIdx + delta + navigable.count) % navigable.count
            } else {
                nextIndex = delta > 0 ? 0 : (navigable.count - 1)
            }
            let target = navigable[nextIndex]
            selectedCalendarDay = target.entry.dayKey
            pinnedItem = target.item
            hoveredItem = target.item
            return target.item
        }

        var visiblePool: [TrackedDisplayItem] = []
        var seenIDs = Set<String>()
        let isSearching = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !QuickCommandParser.isCommandInput(searchText)

        for section in SidebarSection.allCases where expandedSections.contains(section) {
            let rawItems: [TrackedDisplayItem]
            switch section {
            case .overview: rawItems = overviewItems
            case .notifications: rawItems = notificationItems
            case .conferences: rawItems = conferenceItems
            case .journals: rawItems = (journalSubTab == 0) ? specialIssueItems : coreJournalItems
            case .revisions: rawItems = showArchivedWorks ? (personalRevisionItems + archivedWorkItems) : personalRevisionItems
            }
            let capped = (showAllItemsInSections.contains(section) || isSearching)
                ? rawItems
                : Array(rawItems.prefix(50))
            for item in capped where seenIDs.insert(item.id).inserted {
                visiblePool.append(item)
            }
        }

        guard !visiblePool.isEmpty else { return nil }
        let currentID = inspectedItem?.id
        let nextIndex: Int
        if let curIdx = visiblePool.firstIndex(where: { $0.id == currentID }) {
            nextIndex = (curIdx + delta + visiblePool.count) % visiblePool.count
        } else {
            nextIndex = delta > 0 ? 0 : (visiblePool.count - 1)
        }
        let chosen = visiblePool[nextIndex]
        pinnedItem = chosen
        hoveredItem = chosen
        return chosen
    }

    public func jumpCalendarToNearestEntry() {
        let snap = currentCalendarSnapshot()
        guard let target = AcademicCalendarEngine.nearestFocusEntry(in: snap.allEntries, now: now) else {
            jumpCalendarToToday()
            return
        }
        selectCalendarEntry(target)
    }

    public func selectCalendarDay(_ dayKey: CalendarDayKey, autoPinFirstEntry: Bool = true) {
        calendarYear = dayKey.year
        calendarMonth = dayKey.month
        selectedCalendarDay = dayKey
        if autoPinFirstEntry {
            let snap = currentCalendarSnapshot()
            if let first = snap.selectedDayEntries.first,
               let resolved = resolveDisplayItem(byID: first.linkedDisplayItemID) {
                pinnedItem = resolved
            }
        }
    }

    public func selectCalendarEntry(_ entry: CalendarEventEntry) {
        calendarYear = entry.dayKey.year
        calendarMonth = entry.dayKey.month
        selectedCalendarDay = entry.dayKey
        if let resolved = resolveDisplayItem(byID: entry.linkedDisplayItemID) {
            pinnedItem = resolved
        }
    }

    private func autoFocusNearestCalendarEntryIfMonthEmpty() {
        let snap = currentCalendarSnapshot()
        guard snap.monthEntries.isEmpty,
              let target = AcademicCalendarEngine.nearestFocusEntry(in: snap.allEntries, now: now) else {
            return
        }
        calendarYear = target.dayKey.year
        calendarMonth = target.dayKey.month
        selectedCalendarDay = target.dayKey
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

        let (updated, newDiffs, isFirstCacheHydration) = await service.fetchRemoteUpdates(
            previousSnapshot: snapshot,
            watchedKeys: preferences.watchedVenueKeys,
            enabledDomains: preferences.enabledDomains
        )
        self.snapshot = updated
        let syncedAt = Date()
        self.lastSyncDate = syncedAt
        service.saveJSON(SyncStatusRecord(lastSyncDate: syncedAt), fileName: "sync_status.json")
        if !newDiffs.isEmpty && !isFirstCacheHydration {
            self.diffNotices.insert(contentsOf: newDiffs, at: 0)
            await NotificationScheduler.shared.postImmediateDiffNotices(newDiffs)
        }
        recomputeAll()
        await scheduleSystemNotifications()
        if !silent {
            showToast(newDiffs.isEmpty || isFirstCacheHydration
                      ? "已同步最新 CCF 会议与期刊特刊数据"
                      : "发现 \(newDiffs.count) 条最新截稿/特刊变更")
        }
    }

    public func scheduleSystemNotifications() async {
        guard preferences.notifyAllWatchedAndRevisions else { return }
        await NotificationScheduler.shared.rescheduleReminders(
            items: allWatchedAndPersonalTargets,
            leadDays: preferences.reminderLeadDays,
            now: now
        )
    }

    private func armUndoSnapshot(
        previousWorks: [ResearchWorkProject],
        previousPinnedWorkID: String?,
        previousActiveSprint: ActiveSprintConfig? = nil,
        message: String
    ) {
        undoExpiryTask?.cancel()
        deletedWorksUndoSnapshot = previousWorks
        deletedPinnedWorkID = previousPinnedWorkID
        deletedActiveSprintSnapshot = previousActiveSprint
        canUndoDelete = true
        toastMessage = message
        undoExpiryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 6_500_000_000)
            guard !Task.isCancelled, let self else { return }
            self.canUndoDelete = false
            self.deletedWorksUndoSnapshot = nil
            self.deletedPinnedWorkID = nil
            self.deletedActiveSprintSnapshot = nil
            if self.toastMessage == message {
                self.toastMessage = nil
            }
        }
    }

    public func showToast(_ text: String) {
        undoExpiryTask?.cancel()
        canUndoDelete = false
        deletedWorksUndoSnapshot = nil
        deletedPinnedWorkID = nil
        deletedActiveSprintSnapshot = nil
        toastMessage = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if toastMessage == text && !canUndoDelete {
                toastMessage = nil
            }
        }
    }

    // MARK: - Core Computation & Filtering (100% Domain-Neutral Chronological Ordering)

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

        func buildWorkDisplayItem(_ work: ResearchWorkProject) -> TrackedDisplayItem {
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
                roundComment: work.isArchived ? "已归档 · \(work.currentStatusText)" : work.currentStatusText,
                targetDate: work.isArchived ? nil : work.nextDeadline,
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

        let sortedActiveWorks = researchWorks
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
            .map(buildWorkDisplayItem)

        let sortedArchivedWorks = researchWorks
            .filter(\.isArchived)
            .sorted { a, b in
                let ta = a.latestEvent?.timestamp ?? a.createdAt
                let tb = b.latestEvent?.timestamp ?? b.createdAt
                return ta > tb
            }
            .map(buildWorkDisplayItem)

        self.unfilteredConferences = allSubs
        self.unfilteredNotifications = allNotifs
        self.unfilteredSpecialIssues = allSIs
        self.unfilteredJournals = allJournals
        self.unfilteredActiveWorks = sortedActiveWorks
        self.unfilteredArchivedWorks = sortedArchivedWorks

        // Domain-Neutral Autocomplete Catalog (keep best CCF rank per acronym, preferring enabled domains on tie)
        var bestByUpperAbbr: [String: (abbr: String, domain: CCFDomain, rank: CCFRank)] = [:]
        func registerSuggestion(abbr: String, domain: CCFDomain, rank: CCFRank) {
            let key = abbr.uppercased()
            if let existing = bestByUpperAbbr[key] {
                let newEnabled = preferences.enabledDomains.contains(domain)
                let oldEnabled = preferences.enabledDomains.contains(existing.domain)
                if newEnabled && !oldEnabled {
                    bestByUpperAbbr[key] = (abbr, domain, rank)
                } else if newEnabled == oldEnabled && rank < existing.rank {
                    bestByUpperAbbr[key] = (abbr, domain, rank)
                }
            } else {
                bestByUpperAbbr[key] = (abbr, domain, rank)
            }
        }
        for c in snapshot.conferences {
            if let dom = CCFDomain(rawValue: c.sub),
               let r = CCFRank(rawValue: c.rank.ccf ?? "N"),
               r != .N {
                registerSuggestion(abbr: c.title, domain: dom, rank: r)
            }
        }
        for j in snapshot.journals where j.ccfRank != .N {
            registerSuggestion(abbr: j.abbr, domain: j.domain, rank: j.ccfRank)
        }
        self.allVenueSuggestions = bestByUpperAbbr.values.sorted { a, b in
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
            if item.abbr.lowercased().contains(query) ||
                item.fullName.lowercased().contains(query) ||
                item.domain.shortName.lowercased().contains(query) ||
                item.domain.fullName.lowercased().contains(query) ||
                item.domain.rawValue.lowercased() == query ||
                item.milestoneKind.label.lowercased().contains(query) ||
                (item.yearLabel?.lowercased().contains(query) ?? false) ||
                (item.place?.lowercased().contains(query) ?? false) ||
                (item.roundComment?.lowercased().contains(query) ?? false) ||
                (item.cycleNote?.lowercased().contains(query) ?? false) ||
                (item.publisher?.lowercased().contains(query) ?? false) {
                return true
            }
            if let work = item.workProject {
                return work.events.contains { ev in
                    ev.venueAbbr.lowercased().contains(query) ||
                    ev.note.lowercased().contains(query) ||
                    (ev.manuscriptID?.lowercased().contains(query) ?? false)
                }
            }
            return false
        }

        let filteredConfs = sortChronologicallyNeutral(allSubs.filter { matchesFilter($0) })
        let filteredNotifs = sortChronologicallyNeutral(allNotifs.filter { matchesFilter($0) })
        let filteredSIs = sortChronologicallyNeutral(allSIs.filter { matchesFilter($0) })
        let filteredRevs = sortedActiveWorks.filter { matchesFilter($0, ignoreDomainRankForPersonal: true) }
        let filteredArchived = sortedArchivedWorks.filter { matchesFilter($0, ignoreDomainRankForPersonal: true) }

        let filteredJournals = allJournals
            .filter { matchesFilter($0) }
            .sorted { a, b in
                let aWatched = isWatched(a)
                let bWatched = isWatched(b)
                if aWatched != bWatched { return aWatched }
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
        self.archivedWorkItems = filteredArchived

        // Overview combines: Personal Research Works with active deadlines + Watched active items + Urgent (<= 21 days) items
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
            let da = a.targetDate ?? .distantFuture
            let db = b.targetDate ?? .distantFuture
            if da != db { return da < db }
            return a.rank < b.rank
        }
        self.overviewItems = Array(overviewPool.prefix(25))

        // Refresh or cleanly migrate/clear pinnedItem when underlying state transitions
        if let pinned = pinnedItem {
            let allUnfiltered = sortedActiveWorks + sortedArchivedWorks + allSubs + allNotifs + allSIs + allJournals
            if let refreshed = allUnfiltered.first(where: { $0.id == pinned.id }) {
                pinnedItem = refreshed
            } else if pinned.category == .conferenceSubmission,
                      let transitionedNotif = allNotifs.first(where: { $0.watchKey == pinned.watchKey }) {
                pinnedItem = transitionedNotif
            } else {
                pinnedItem = nil
            }
        }
    }

    private func sortChronologicallyNeutral(_ items: [TrackedDisplayItem]) -> [TrackedDisplayItem] {
        items.sorted { a, b in
            let da = a.targetDate ?? .distantFuture
            let db = b.targetDate ?? .distantFuture
            if da != db { return da < db }
            let aWatch = isWatched(a)
            let bWatch = isWatched(b)
            if aWatch != bWatch { return aWatch }
            if a.rank != b.rank { return a.rank < b.rank }
            return a.abbr < b.abbr
        }
    }

    private func startTimers(enableBackgroundNetworking: Bool) {
        clockTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let tickNow = Date()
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
        if enableBackgroundNetworking {
            refreshTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.refreshRemoteFeeds(silent: true)
                }
            }
        }
    }
}
