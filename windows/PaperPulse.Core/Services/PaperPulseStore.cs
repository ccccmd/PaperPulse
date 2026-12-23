using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using System.Runtime.CompilerServices;
using System.Threading.Tasks;
using PaperPulse.Core.Models;

namespace PaperPulse.Core.Services
{
    public sealed class PaperPulseStore : INotifyPropertyChanged
    {
        public event PropertyChangedEventHandler? PropertyChanged;
        public event Action<string, string>? SystemNotificationRequested;

        private readonly PaperPulseDataService _service;
        public LaunchAtLoginService LaunchAtLogin { get; }
        private LoadedSnapshot _snapshot;
        private readonly HashSet<string> _firedReminderTokens = new HashSet<string>();

        // UI State
        private bool _isExpanded = true;
        private SidebarSection _activeSection = SidebarSection.Overview;
        private int _journalSubTab;
        private bool _showArchivedWorks;
        private TrackedDisplayItem? _hoveredItem;
        private TrackedDisplayItem? _pinnedItem;
        private string _searchText = string.Empty;
        private bool _isShowingAddRevision;
        private string? _editingWorkIdForNewEvent;
        private string? _editingExistingWorkMetadataId;
        private bool _isShowingSettings;
        private bool _isShowingDomainPopover;
        private bool _isShowingCalendarView;
        private CalendarScopeFilter _calendarScope = CalendarScopeFilter.All;
        private int _calendarYear = CalendarDayKey.FromDate(DateTimeOffset.Now).Year;
        private int _calendarMonth = CalendarDayKey.FromDate(DateTimeOffset.Now).Month;
        private CalendarDayKey _selectedCalendarDay = CalendarDayKey.FromDate(DateTimeOffset.Now);
        private int _calendarSlideDirection = 1;
        private bool _isScreenMirrored;
        private DateTimeOffset _now = DateTimeOffset.Now;
        private bool _isSyncing;
        private DateTimeOffset? _lastSyncDate;
        private string? _toastMessage;
        private bool _canUndoDelete;
        private int _undoGeneration;
        private List<ResearchWorkProject>? _deletedWorksUndoSnapshot;
        private string? _deletedPinnedWorkId;
        private ActiveSprintConfig? _deletedActiveSprintSnapshot;
        private int _celebrationBurstToken;
        private int _sprintIgnitionToken;
        private bool _sprintIgnitionIsAllClear;

        private sealed class SyncStatusRecord
        {
            public DateTimeOffset? LastSyncDate { get; set; }
        }

        public HashSet<SidebarSection> ExpandedSections { get; } = new HashSet<SidebarSection>
        {
            SidebarSection.Overview,
            SidebarSection.Notifications
        };

        public HashSet<SidebarSection> ShowAllItemsInSections { get; } = new HashSet<SidebarSection>();

        public string PrefilledRevisionVenue { get; private set; } = string.Empty;
        public CCFDomain PrefilledRevisionDomain { get; private set; } = CCFDomain.DS;
        public CCFRank PrefilledRevisionRank { get; private set; } = CCFRank.A;
        public DateTimeOffset? PrefilledTargetDeadline { get; private set; }
        public DateTimeOffset? PrefilledEventDate { get; private set; }

        public UserPreferences Preferences { get; private set; }
        public List<ResearchWorkProject> ResearchWorks { get; private set; }
        public List<FeedDiffNotice> DiffNotices { get; private set; }
        public ActiveSprintConfig? ActiveSprint { get; private set; }
        public LocalPdfPageStatus? SprintPdfStatus { get; private set; }

        // Filtered Display Lists
        public List<TrackedDisplayItem> OverviewItems { get; private set; } = new List<TrackedDisplayItem>();
        public List<TrackedDisplayItem> NotificationItems { get; private set; } = new List<TrackedDisplayItem>();
        public List<TrackedDisplayItem> ConferenceItems { get; private set; } = new List<TrackedDisplayItem>();
        public List<TrackedDisplayItem> SpecialIssueItems { get; private set; } = new List<TrackedDisplayItem>();
        public List<TrackedDisplayItem> CoreJournalItems { get; private set; } = new List<TrackedDisplayItem>();
        public List<TrackedDisplayItem> PersonalRevisionItems { get; private set; } = new List<TrackedDisplayItem>();
        public List<TrackedDisplayItem> ArchivedWorkItems { get; private set; } = new List<TrackedDisplayItem>();
        public List<VenueCatalogEntry> AllVenueSuggestions { get; private set; } = new List<VenueCatalogEntry>();

        // Unfiltered Master Pools
        private List<TrackedDisplayItem> _unfilteredConferences = new List<TrackedDisplayItem>();
        private List<TrackedDisplayItem> _unfilteredNotifications = new List<TrackedDisplayItem>();
        private List<TrackedDisplayItem> _unfilteredSpecialIssues = new List<TrackedDisplayItem>();
        private List<TrackedDisplayItem> _unfilteredJournals = new List<TrackedDisplayItem>();
        private List<TrackedDisplayItem> _unfilteredActiveWorks = new List<TrackedDisplayItem>();
        private List<TrackedDisplayItem> _unfilteredArchivedWorks = new List<TrackedDisplayItem>();

        public PaperPulseStore(PaperPulseDataService? service = null, LaunchAtLoginService? launchAtLoginService = null)
        {
            _service = service ?? new PaperPulseDataService();
            LaunchAtLogin = launchAtLoginService ?? new LaunchAtLoginService();
            _snapshot = _service.LoadInitialSnapshot();
            Preferences = _service.LoadUserFile<UserPreferences>("user_preferences.json") ?? new UserPreferences();
            if (Preferences.EnabledDomains.Count == 0)
            {
                Preferences.EnabledDomains = new HashSet<CCFDomain>(DomainAndRankExtensions.AllDomains);
            }
            if (Preferences.EnabledRanks.Count == 0)
            {
                Preferences.EnabledRanks = new HashSet<CCFRank>(DomainAndRankExtensions.StandardTiers);
            }
            ResearchWorks = _service.LoadUserFile<List<ResearchWorkProject>>("research_works.json") ?? new List<ResearchWorkProject>();
            DiffNotices = _service.LoadUserFile<List<FeedDiffNotice>>("feed_diffs.json") ?? new List<FeedDiffNotice>();
            ActiveSprint = _service.LoadUserFile<ActiveSprintConfig>("active_sprint.json");
            _lastSyncDate = _service.LoadUserFile<SyncStatusRecord>("sync_status.json")?.LastSyncDate;

            RefreshSprintPdfStatus();
            RecomputeAll();
        }

        public bool IsExpanded
        {
            get => _isExpanded;
            set { if (_isExpanded != value) { _isExpanded = value; NotifyChanged(); } }
        }

        public SidebarSection ActiveSection
        {
            get => _activeSection;
            set { if (_activeSection != value) { _activeSection = value; NotifyChanged(); } }
        }

        public int JournalSubTab
        {
            get => _journalSubTab;
            set { if (_journalSubTab != value) { _journalSubTab = value; NotifyChanged(); } }
        }

        public bool ShowArchivedWorks
        {
            get => _showArchivedWorks;
            set { if (_showArchivedWorks != value) { _showArchivedWorks = value; NotifyChanged(); } }
        }

        public TrackedDisplayItem? HoveredItem
        {
            get => _hoveredItem;
            set { if (!ReferenceEquals(_hoveredItem, value)) { _hoveredItem = value; NotifyChanged(); NotifyChanged(nameof(InspectedItem)); } }
        }

        public TrackedDisplayItem? PinnedItem
        {
            get => _pinnedItem;
            set { if (!ReferenceEquals(_pinnedItem, value)) { _pinnedItem = value; NotifyChanged(); NotifyChanged(nameof(InspectedItem)); } }
        }

        public TrackedDisplayItem? InspectedItem => _pinnedItem ?? _hoveredItem;

        public string SearchText
        {
            get => _searchText;
            set
            {
                if (_searchText != value)
                {
                    _searchText = value;
                    if (!string.IsNullOrWhiteSpace(value) && !QuickCommandParser.IsCommandInput(value))
                    {
                        foreach (var sec in DomainAndRankExtensions.AllSections) ExpandedSections.Add(sec);
                    }
                    RecomputeAll();
                    NotifyChanged();
                }
            }
        }

        public bool IsShowingAddRevision
        {
            get => _isShowingAddRevision;
            set { if (_isShowingAddRevision != value) { _isShowingAddRevision = value; NotifyChanged(); } }
        }

        public string? EditingWorkIdForNewEvent
        {
            get => _editingWorkIdForNewEvent;
            set { if (_editingWorkIdForNewEvent != value) { _editingWorkIdForNewEvent = value; NotifyChanged(); } }
        }

        public string? EditingExistingWorkMetadataId
        {
            get => _editingExistingWorkMetadataId;
            set { if (_editingExistingWorkMetadataId != value) { _editingExistingWorkMetadataId = value; NotifyChanged(); } }
        }

        public bool IsShowingSettings
        {
            get => _isShowingSettings;
            set { if (_isShowingSettings != value) { _isShowingSettings = value; NotifyChanged(); } }
        }

        public bool IsShowingDomainPopover
        {
            get => _isShowingDomainPopover;
            set { if (_isShowingDomainPopover != value) { _isShowingDomainPopover = value; NotifyChanged(); } }
        }

        public bool IsShowingCalendarView
        {
            get => _isShowingCalendarView;
            set { if (_isShowingCalendarView != value) { _isShowingCalendarView = value; NotifyChanged(); } }
        }

        public CalendarScopeFilter CalendarScope
        {
            get => _calendarScope;
            set { if (_calendarScope != value) { _calendarScope = value; NotifyChanged(); } }
        }

        public int CalendarYear
        {
            get => _calendarYear;
            set { if (_calendarYear != value) { _calendarYear = value; NotifyChanged(); } }
        }

        public int CalendarMonth
        {
            get => _calendarMonth;
            set { if (_calendarMonth != value) { _calendarMonth = value; NotifyChanged(); } }
        }

        public CalendarDayKey SelectedCalendarDay
        {
            get => _selectedCalendarDay;
            set { if (_selectedCalendarDay != value) { _selectedCalendarDay = value; NotifyChanged(); } }
        }

        public DateTimeOffset Now => _now;
        public bool IsSyncing => _isSyncing;
        public DateTimeOffset? LastSyncDate => _lastSyncDate;
        public string? ToastMessage => _toastMessage;
        public bool CanUndoDelete => _canUndoDelete;
        public int CalendarSlideDirection => _calendarSlideDirection;
        public int CelebrationBurstToken => _celebrationBurstToken;
        public int SprintIgnitionToken => _sprintIgnitionToken;
        public bool SprintIgnitionIsAllClear => _sprintIgnitionIsAllClear;
        public bool IsPrivacyMaskActive => Preferences.PresentationPrivacyMode || _isScreenMirrored;
        public string MaskedWorkTitle(string rawTitle) => IsPrivacyMaskActive ? "在投稿件" : rawTitle;
        public int UnreadDiffCount => DiffNotices.Count(d => !d.IsRead);
        public int ArchivedWorkCount => ResearchWorks.Count(w => w.IsArchived);

        public int UrgentBadgeCount
        {
            get
            {
                var seen = new HashSet<string>();
                var count = 0;
                foreach (var item in ConferenceItems.Concat(NotificationItems).Concat(SpecialIssueItems).Concat(PersonalRevisionItems))
                {
                    if (seen.Add(item.Id) && DeadlineTimeEngine.IsUrgent(item.TargetDate, _now))
                    {
                        count++;
                    }
                }
                return count;
            }
        }

        public List<TrackedDisplayItem> AllWatchedAndPersonalTargets
        {
            get
            {
                var result = new List<TrackedDisplayItem>();
                var seen = new HashSet<string>();
                var pool = _unfilteredActiveWorks
                    .Concat(_unfilteredConferences)
                    .Concat(_unfilteredNotifications)
                    .Concat(_unfilteredSpecialIssues);
                foreach (var item in pool)
                {
                    if (item.TargetDate != null &&
                        (item.Category == TrackedCategory.PersonalRevision || IsWatched(item)) &&
                        seen.Add(item.Id))
                    {
                        result.Add(item);
                    }
                }
                result.Sort((a, b) => Nullable.Compare(a.TargetDate, b.TargetDate));
                return result;
            }
        }

        public ParsedQuickCommand? LiveQuickCommandPreview =>
            QuickCommandParser.Parse(_searchText, AllVenueSuggestions, _now);

        public bool IsSprinting(TrackedDisplayItem item)
        {
            if (ActiveSprint == null) return false;
            if (!string.IsNullOrEmpty(ActiveSprint.TargetItemId))
            {
                return ActiveSprint.TargetItemId == item.Id;
            }
            return ActiveSprintItem?.Id == item.Id;
        }

        public TrackedDisplayItem? ActiveSprintItem
        {
            get
            {
                if (ActiveSprint == null) return null;
                var masterPool = _unfilteredActiveWorks
                    .Concat(_unfilteredConferences)
                    .Concat(_unfilteredNotifications)
                    .Concat(_unfilteredSpecialIssues)
                    .ToList();
                if (!string.IsNullOrEmpty(ActiveSprint.TargetItemId))
                {
                    var exact = masterPool.FirstOrDefault(x => x.Id == ActiveSprint.TargetItemId);
                    if (exact != null) return exact;
                }
                return masterPool
                    .Where(x => x.WatchKey == ActiveSprint.TargetWatchKey || x.Id == ActiveSprint.TargetWatchKey)
                    .OrderBy(x => x.TargetDate ?? DateTimeOffset.MaxValue)
                    .FirstOrDefault();
            }
        }

        public TrackedDisplayItem? PrimaryAmbientTarget
        {
            get
            {
                var sp = ActiveSprintItem;
                if (sp?.TargetDate != null) return sp;
                return OverviewItems.FirstOrDefault(x => x.TargetDate != null)
                       ?? ConferenceItems.FirstOrDefault(x => x.TargetDate != null)
                       ?? _unfilteredConferences.FirstOrDefault(x => x.TargetDate != null);
            }
        }

        public string TraySummaryText
        {
            get
            {
                if (ActiveSprintItem?.TargetDate is { } spDate)
                {
                    return $"🔥 {ActiveSprintItem.Abbr} · {DeadlineTimeEngine.FormatCompactCountdown(spDate, _now)}";
                }
                if (OverviewItems.FirstOrDefault()?.TargetDate is { } ovDate)
                {
                    return $"{OverviewItems[0].Abbr} · {DeadlineTimeEngine.FormatCompactCountdown(ovDate, _now)}";
                }
                if (ConferenceItems.FirstOrDefault()?.TargetDate is { } cfDate)
                {
                    return $"{ConferenceItems[0].Abbr} · {DeadlineTimeEngine.FormatCompactCountdown(cfDate, _now)}";
                }
                return "PaperPulse";
            }
        }

        public List<string> DynamicNeutralVenuePresets
        {
            get
            {
                var result = new List<string>();
                var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

                foreach (var item in _unfilteredConferences.Concat(_unfilteredJournals))
                {
                    if (IsWatched(item) && seen.Add(item.Abbr))
                    {
                        result.Add(item.Abbr);
                        if (result.Count >= 5) break;
                    }
                }

                foreach (var dom in DomainAndRankExtensions.AllDomains)
                {
                    if (Preferences.EnabledDomains.Contains(dom))
                    {
                        var rep = dom.RepresentativeVenueAbbr();
                        if (seen.Add(rep))
                        {
                            result.Add(rep);
                            if (result.Count >= 10) break;
                        }
                    }
                }

                return result;
            }
        }

        public void UpdateScreenMirroringState(bool mirrored)
        {
            if (_isScreenMirrored != mirrored)
            {
                _isScreenMirrored = mirrored;
                NotifyChanged(nameof(IsPrivacyMaskActive));
            }
        }

        public void SavePreferences(bool recomputeFilters = false)
        {
            _service.SaveJson(Preferences, "user_preferences.json");
            if (recomputeFilters)
            {
                RecomputeAll();
            }
            else
            {
                NotifyChanged(nameof(Preferences));
                NotifyChanged(nameof(IsPrivacyMaskActive));
            }
        }

        public bool IsWatched(TrackedDisplayItem item) =>
            Preferences.WatchedVenueKeys.Contains(item.WatchKey);

        public void ToggleWatch(TrackedDisplayItem item)
        {
            if (Preferences.WatchedVenueKeys.Contains(item.WatchKey))
            {
                Preferences.WatchedVenueKeys.Remove(item.WatchKey);
                ShowToast($"已取消关注 {item.Abbr}");
            }
            else
            {
                Preferences.WatchedVenueKeys.Add(item.WatchKey);
                ShowToast($"★ 已关注 {item.Abbr}，将提前推送提醒");
            }
            SavePreferences(recomputeFilters: true);
        }

        public void ToggleRankFilter(CCFRank rank)
        {
            if (Preferences.EnabledRanks.Count == 3)
            {
                Preferences.EnabledRanks = new HashSet<CCFRank> { rank };
            }
            else if (Preferences.EnabledRanks.Contains(rank))
            {
                if (Preferences.EnabledRanks.Count > 1) Preferences.EnabledRanks.Remove(rank);
            }
            else
            {
                Preferences.EnabledRanks.Add(rank);
            }
            SavePreferences(recomputeFilters: true);
        }

        public void SelectAllRanks()
        {
            Preferences.EnabledRanks = new HashSet<CCFRank>(DomainAndRankExtensions.StandardTiers);
            SavePreferences(recomputeFilters: true);
        }

        public void ToggleDomain(CCFDomain domain)
        {
            if (Preferences.EnabledDomains.Contains(domain))
            {
                if (Preferences.EnabledDomains.Count > 1) Preferences.EnabledDomains.Remove(domain);
            }
            else
            {
                Preferences.EnabledDomains.Add(domain);
            }
            SavePreferences(recomputeFilters: true);
        }

        public void EnableAllTenDomains()
        {
            Preferences.EnabledDomains = new HashSet<CCFDomain>(DomainAndRankExtensions.AllDomains);
            SavePreferences(recomputeFilters: true);
            ShowToast("已开启 CCF 全部 10 大计算机方向");
        }

        public void FocusOnlyDomain(CCFDomain domain)
        {
            Preferences.EnabledDomains = new HashSet<CCFDomain> { domain };
            SavePreferences(recomputeFilters: true);
            ShowToast($"已单独聚焦「{domain} {domain.ShortName()}」");
        }

        public void InvertDomainSelection()
        {
            var inverted = new HashSet<CCFDomain>(DomainAndRankExtensions.AllDomains.Except(Preferences.EnabledDomains));
            if (inverted.Count == 0)
            {
                Preferences.EnabledDomains = new HashSet<CCFDomain> { DomainAndRankExtensions.AllDomains[0] };
                ShowToast("已切换至单学科筛选（点击任意学科可自由组合）");
            }
            else
            {
                Preferences.EnabledDomains = inverted;
                ShowToast($"已反选为 {inverted.Count} 个 CCF 学科方向");
            }
            SavePreferences(recomputeFilters: true);
        }

        public void ToggleActiveSprint(TrackedDisplayItem item)
        {
            if (IsSprinting(item))
            {
                ActiveSprint = null;
                _service.DeleteUserFile("active_sprint.json");
                RefreshSprintPdfStatus();
                ShowToast("已退出冲刺模式");
            }
            else
            {
                var title = !string.IsNullOrWhiteSpace(item.YearLabel) ? $"{item.Abbr} {item.YearLabel}" : item.Abbr;
                ActiveSprint = new ActiveSprintConfig
                {
                    TargetWatchKey = item.WatchKey,
                    TargetItemId = item.Id,
                    TargetDisplayTitle = title
                };
                _service.SaveJson(ActiveSprint, "active_sprint.json");
                if (!IsWatched(item) && item.Category != TrackedCategory.PersonalRevision)
                {
                    Preferences.WatchedVenueKeys.Add(item.WatchKey);
                    SavePreferences(recomputeFilters: true);
                }
                RefreshSprintPdfStatus();
                _sprintIgnitionIsAllClear = false;
                _sprintIgnitionToken++;
                NotifyChanged(nameof(SprintIgnitionToken));
                ShowToast($"🔥 已开启 {title} 截稿冲刺舱");
            }
            NotifyChanged(nameof(ActiveSprint));
            NotifyChanged(nameof(ActiveSprintItem));
        }

        public void ToggleSprintChecklistItem(string id)
        {
            if (ActiveSprint == null) return;
            var target = ActiveSprint.Checklist.FirstOrDefault(c => c.Id == id);
            if (target == null) return;
            var wasAllDone = ActiveSprint.CompletedCount == ActiveSprint.Checklist.Count;
            target.IsDone = !target.IsDone;
            _service.SaveJson(ActiveSprint, "active_sprint.json");
            NotifyChanged(nameof(ActiveSprint));
            if (!wasAllDone && ActiveSprint.CompletedCount == ActiveSprint.Checklist.Count)
            {
                _sprintIgnitionIsAllClear = true;
                _sprintIgnitionToken++;
                NotifyChanged(nameof(SprintIgnitionToken));
                ShowToast($"✨ 冲刺自检 {ActiveSprint.Checklist.Count}/{ActiveSprint.Checklist.Count} 全部就绪，祝顺利中稿！");
            }
        }

        public void TriggerCelebrationBurst()
        {
            if (!Preferences.EnableDynamicEffects) return;
            _celebrationBurstToken++;
            NotifyChanged(nameof(CelebrationBurstToken));
        }

        public void LinkLocalPaperPdf(string path, int? pageLimit = null)
        {
            if (ActiveSprint == null) return;
            ActiveSprint.LinkedPdfPath = path;
            if (pageLimit.HasValue) ActiveSprint.PageLimit = Math.Max(1, pageLimit.Value);
            _service.SaveJson(ActiveSprint, "active_sprint.json");
            RefreshSprintPdfStatus();
            ShowToast("已绑定本地论文 PDF 页数监控");
        }

        public void AdjustSprintPageLimit(int delta)
        {
            if (ActiveSprint == null) return;
            ActiveSprint.PageLimit = Math.Clamp(ActiveSprint.PageLimit + delta, 2, 60);
            _service.SaveJson(ActiveSprint, "active_sprint.json");
            RefreshSprintPdfStatus();
            NotifyChanged(nameof(ActiveSprint));
        }

        public void ClearActiveSprint()
        {
            ActiveSprint = null;
            _service.DeleteUserFile("active_sprint.json");
            RefreshSprintPdfStatus();
            NotifyChanged(nameof(ActiveSprint));
            NotifyChanged(nameof(ActiveSprintItem));
        }

        public void RefreshSprintPdfStatus()
        {
            SprintPdfStatus = ActiveSprint == null
                ? null
                : LocalPdfPageInspector.Inspect(ActiveSprint.LinkedPdfPath, ActiveSprint.PageLimit);
            NotifyChanged(nameof(SprintPdfStatus));
        }

        public (string AnchorLabel, List<RelayRecommendation> Relays) RelayRecommendations(TrackedDisplayItem item) =>
            ResubmissionRelayEngine.RecommendRelayTargets(
                item,
                _unfilteredConferences,
                _unfilteredSpecialIssues,
                _unfilteredJournals);

        public void JumpToRelayTarget(RelayRecommendation relay)
        {
            FocusDisplayItemById(relay.TargetItemId);
        }

        public TrackedDisplayItem? FocusDisplayItemById(string? id)
        {
            var match = ResolveDisplayItemById(id);
            if (match != null)
            {
                PinnedItem = match;
                HoveredItem = match;
            }
            return match;
        }

        public List<DeadlineCollisionAlert> DeadlineCollisions(TrackedDisplayItem item) =>
            WorkspaceBackupAndCollisionEngine.DetectCollisions(item, AllWatchedAndPersonalTargets, _now);

        public string SyncStatusLabel
        {
            get
            {
                if (_isSyncing) return "同步中...";
                if (_lastSyncDate == null) return "离线库就绪";
                var localLast = _lastSyncDate.Value.ToLocalTime();
                if ((_now - localLast).TotalSeconds < 90) return "刚刚同步";
                return localLast.Date == _now.ToLocalTime().Date
                    ? $"{localLast:HH:mm} 已同步"
                    : $"{localLast:MM-dd} 已同步";
            }
        }

        public bool HasCustomFilterOrSearch =>
            !string.IsNullOrWhiteSpace(_searchText) ||
            Preferences.EnabledDomains.Count < DomainAndRankExtensions.AllDomains.Length ||
            Preferences.EnabledRanks.Count < DomainAndRankExtensions.StandardTiers.Length;

        public void ResetAllFiltersAndSearch()
        {
            _searchText = string.Empty;
            Preferences.EnabledDomains = new HashSet<CCFDomain>(DomainAndRankExtensions.AllDomains);
            Preferences.EnabledRanks = new HashSet<CCFRank>(DomainAndRankExtensions.StandardTiers);
            SavePreferences(recomputeFilters: true);
            NotifyChanged(nameof(SearchText));
            ShowToast("已重置全部搜索与学科/等级筛选");
        }

        public DateTimeOffset? SuggestedDeadline(string? abbr)
        {
            if (string.IsNullOrWhiteSpace(abbr)) return null;
            var clean = abbr.Trim();
            var conf = _unfilteredConferences.FirstOrDefault(x => string.Equals(x.Abbr, clean, StringComparison.OrdinalIgnoreCase));
            if (conf?.TargetDate != null) return conf.TargetDate;
            var si = _unfilteredSpecialIssues.FirstOrDefault(x => string.Equals(x.Abbr, clean, StringComparison.OrdinalIgnoreCase));
            return si?.TargetDate;
        }

        public bool ExecuteQuickCommandIfPresent()
        {
            var cmd = LiveQuickCommandPreview;
            if (cmd == null) return false;

            var existingSameVenue = string.IsNullOrWhiteSpace(cmd.Note)
                ? ResearchWorks.FirstOrDefault(w => !w.IsArchived && string.Equals(w.CurrentVenueAbbr, cmd.VenueAbbr, StringComparison.OrdinalIgnoreCase))
                : null;

            if (existingSameVenue != null)
            {
                AppendJourneyEvent(
                    existingSameVenue.Id,
                    cmd.EventKind,
                    DateTimeOffset.Now,
                    cmd.VenueAbbr,
                    cmd.Domain,
                    cmd.Rank,
                    null,
                    null,
                    cmd.StageLabel,
                    cmd.Deadline);
            }
            else
            {
                var title = string.IsNullOrWhiteSpace(cmd.Note) ? $"{cmd.VenueAbbr} 在研工作" : cmd.Note;
                CreateResearchWork(
                    title,
                    cmd.VenueAbbr,
                    cmd.Domain,
                    cmd.Rank,
                    cmd.EventKind,
                    DateTimeOffset.Now,
                    null,
                    null,
                    cmd.StageLabel,
                    cmd.Deadline);
            }

            _searchText = string.Empty;
            RecomputeAll();
            NotifyChanged(nameof(SearchText));
            return true;
        }

        public ResearchWorkProject CreateResearchWork(
            string title,
            string venueAbbr,
            CCFDomain domain,
            CCFRank rank,
            SubmissionEventKind initialKind,
            DateTimeOffset eventDate,
            string? manuscriptId,
            string? reviewScores,
            string note,
            DateTimeOffset? nextDeadline)
        {
            var ev = new SubmissionJourneyEvent
            {
                Kind = initialKind,
                Timestamp = eventDate,
                VenueAbbr = venueAbbr,
                Rank = rank,
                ManuscriptId = NullIfBlank(manuscriptId),
                ReviewScores = NullIfBlank(reviewScores),
                Note = note ?? string.Empty
            };

            var work = new ResearchWorkProject
            {
                Title = title,
                CurrentVenueAbbr = venueAbbr,
                Domain = domain,
                CurrentRank = rank,
                NextDeadline = nextDeadline,
                CreatedAt = eventDate,
                IsArchived = false,
                Events = new List<SubmissionJourneyEvent> { ev }
            };

            ResearchWorks.Insert(0, work);
            ExpandedSections.Add(SidebarSection.Revisions);
            PersistWorksAndRecompute();

            var createdItem = _unfilteredActiveWorks.FirstOrDefault(x => x.WorkProject?.Id == work.Id);
            if (createdItem != null) PinnedItem = createdItem;
            if (initialKind == SubmissionEventKind.Accepted)
            {
                TriggerCelebrationBurst();
                ShowToast($"🎉 恭喜录用！已建立工作档案：{MaskedWorkTitle(title)}");
            }
            else
            {
                ShowToast($"✍️ 已建立工作档案：{MaskedWorkTitle(title)}");
            }
            return work;
        }

        public void AppendJourneyEvent(
            string workId,
            SubmissionEventKind kind,
            DateTimeOffset eventDate,
            string venueAbbr,
            CCFDomain? domain,
            CCFRank rank,
            string? manuscriptId,
            string? reviewScores,
            string note,
            DateTimeOffset? nextDeadline)
        {
            var work = ResearchWorks.FirstOrDefault(w => w.Id == workId);
            if (work == null) return;

            work.Events.Add(new SubmissionJourneyEvent
            {
                Kind = kind,
                Timestamp = eventDate,
                VenueAbbr = venueAbbr,
                Rank = rank,
                ManuscriptId = NullIfBlank(manuscriptId),
                ReviewScores = NullIfBlank(reviewScores),
                Note = note ?? string.Empty
            });

            work.CurrentVenueAbbr = venueAbbr;
            work.CurrentRank = rank;
            if (domain.HasValue)
            {
                work.Domain = domain.Value;
            }
            else if (AllVenueSuggestions.FirstOrDefault(s => string.Equals(s.Abbr, venueAbbr, StringComparison.OrdinalIgnoreCase)) is { } matched)
            {
                work.Domain = matched.Domain;
            }

            if (nextDeadline.HasValue)
            {
                work.NextDeadline = nextDeadline;
            }
            else if (!kind.ExpectsFollowUpDeadline())
            {
                work.NextDeadline = null;
            }

            PersistWorksAndRecompute();
            var refreshed = _unfilteredActiveWorks.FirstOrDefault(x => x.WorkProject?.Id == workId);
            if (refreshed != null) PinnedItem = refreshed;

            if (kind == SubmissionEventKind.Accepted)
            {
                TriggerCelebrationBurst();
            }

            ShowToast(kind == SubmissionEventKind.Accepted
                ? $"🎉 恭喜录用！已记入《{MaskedWorkTitle(work.Title)}》历程"
                : $"已记录新进展：{venueAbbr} · {kind.Label()}");
        }

        public void DeleteJourneyEvent(string workId, string eventId)
        {
            var work = ResearchWorks.FirstOrDefault(w => w.Id == workId);
            if (work == null) return;
            if (work.Events.Count <= 1)
            {
                ShowToast("至少保留一条初始历程记录，如需移除请删除整个工作");
                return;
            }

            var prevSnapshot = ResearchWorks.Select(w => w.Clone()).ToList();
            var prevPinWorkId = PinnedItem?.WorkProject?.Id;
            work.Events.RemoveAll(e => e.Id == eventId);
            if (work.LatestEvent is { } latest)
            {
                work.CurrentVenueAbbr = latest.VenueAbbr;
                work.CurrentRank = latest.Rank;
                if (AllVenueSuggestions.FirstOrDefault(s => string.Equals(s.Abbr, latest.VenueAbbr, StringComparison.OrdinalIgnoreCase)) is { } matched)
                {
                    work.Domain = matched.Domain;
                }
            }

            PersistWorksAndRecompute();
            var refreshed = _unfilteredActiveWorks.Concat(_unfilteredArchivedWorks).FirstOrDefault(x => x.WorkProject?.Id == workId);
            if (refreshed != null) PinnedItem = refreshed;
            ArmUndoSnapshot(prevSnapshot, prevPinWorkId, "已移除一条投稿节点");
        }

        public void ToggleWorkArchived(string workId)
        {
            var work = ResearchWorks.FirstOrDefault(w => w.Id == workId);
            if (work == null) return;
            work.IsArchived = !work.IsArchived;
            if (work.IsArchived &&
                (ActiveSprint?.TargetWatchKey == $"work:{workId}" || ActiveSprint?.TargetItemId == $"work-{workId}"))
            {
                ClearActiveSprint();
            }
            PersistWorksAndRecompute();
            if (work.IsArchived && !ShowArchivedWorks && PinnedItem?.WorkProject?.Id == workId)
            {
                PinnedItem = null;
            }
            else if (!work.IsArchived)
            {
                var restored = _unfilteredActiveWorks.FirstOrDefault(x => x.WorkProject?.Id == workId);
                if (restored != null) PinnedItem = restored;
            }
            ShowToast(work.IsArchived
                ? $"已归档《{MaskedWorkTitle(work.Title)}》"
                : $"已恢复《{MaskedWorkTitle(work.Title)}》至在研列表");
        }

        public void DeleteResearchWork(string workId)
        {
            var target = ResearchWorks.FirstOrDefault(w => w.Id == workId);
            if (target == null) return;
            var prevSnapshot = ResearchWorks.Select(w => w.Clone()).ToList();
            var prevPinWorkId = PinnedItem?.WorkProject?.Id;
            ActiveSprintConfig? clearedSprintSnapshot = null;

            if (ActiveSprint?.TargetWatchKey == $"work:{workId}" || ActiveSprint?.TargetItemId == $"work-{workId}")
            {
                clearedSprintSnapshot = ActiveSprint.Clone();
                ClearActiveSprint();
            }
            ResearchWorks.RemoveAll(w => w.Id == workId);
            if (PinnedItem?.WorkProject?.Id == workId)
            {
                PinnedItem = null;
            }
            PersistWorksAndRecompute();
            ArmUndoSnapshot(prevSnapshot, prevPinWorkId, $"已删除《{MaskedWorkTitle(target.Title)}》", clearedSprintSnapshot);
        }

        public bool UndoLastDelete()
        {
            if (!_canUndoDelete || _deletedWorksUndoSnapshot == null) return false;
            var snapshot = _deletedWorksUndoSnapshot;
            var restorePinId = _deletedPinnedWorkId;
            var restoreSprint = _deletedActiveSprintSnapshot;
            _undoGeneration++;
            _canUndoDelete = false;
            _deletedWorksUndoSnapshot = null;
            _deletedPinnedWorkId = null;
            _deletedActiveSprintSnapshot = null;

            ResearchWorks.Clear();
            ResearchWorks.AddRange(snapshot.Select(w => w.Clone()));
            PersistWorksAndRecompute();

            if (ActiveSprint == null && restoreSprint != null)
            {
                ActiveSprint = restoreSprint;
                _service.SaveJson(ActiveSprint, "active_sprint.json");
                RefreshSprintPdfStatus();
                NotifyChanged(nameof(ActiveSprint));
                NotifyChanged(nameof(ActiveSprintItem));
            }

            if (!string.IsNullOrEmpty(restorePinId))
            {
                var restored = _unfilteredActiveWorks.Concat(_unfilteredArchivedWorks)
                    .FirstOrDefault(x => x.WorkProject?.Id == restorePinId);
                if (restored != null) PinnedItem = restored;
            }
            ShowToast("↩ 已恢复刚删除的科研记录");
            return true;
        }

        public void OpenEditWorkMetadata(string workId)
        {
            var work = ResearchWorks.FirstOrDefault(w => w.Id == workId);
            if (work == null) return;
            EditingExistingWorkMetadataId = work.Id;
            EditingWorkIdForNewEvent = null;
            PrefilledRevisionVenue = work.CurrentVenueAbbr;
            PrefilledRevisionDomain = work.Domain;
            PrefilledRevisionRank = work.CurrentRank;
            PrefilledTargetDeadline = work.NextDeadline;
            PrefilledEventDate = null;
            IsExpanded = true;
            IsShowingDomainPopover = false;
            IsShowingSettings = false;
            IsShowingAddRevision = true;
        }

        public void UpdateResearchWorkMetadata(
            string workId,
            string title,
            string venueAbbr,
            CCFDomain domain,
            CCFRank rank,
            DateTimeOffset? nextDeadline)
        {
            var work = ResearchWorks.FirstOrDefault(w => w.Id == workId);
            if (work == null) return;
            var cleanTitle = (title ?? string.Empty).Trim();
            var cleanVenue = (venueAbbr ?? string.Empty).Trim();
            if (!string.IsNullOrEmpty(cleanTitle)) work.Title = cleanTitle;
            if (!string.IsNullOrEmpty(cleanVenue)) work.CurrentVenueAbbr = cleanVenue;
            work.Domain = domain;
            work.CurrentRank = rank;
            work.NextDeadline = nextDeadline;
            if (work.Events.Count == 1 && work.Events[0].Kind == SubmissionEventKind.Drafting && !string.IsNullOrEmpty(cleanVenue))
            {
                work.Events[0].VenueAbbr = cleanVenue;
                work.Events[0].Rank = rank;
            }
            PersistWorksAndRecompute();
            var refreshed = _unfilteredActiveWorks.Concat(_unfilteredArchivedWorks)
                .FirstOrDefault(x => x.WorkProject?.Id == workId);
            if (refreshed != null) PinnedItem = refreshed;
            ShowToast($"已更新《{MaskedWorkTitle(work.Title)}》工作信息");
        }

        public bool SetLaunchAtLogin(bool enabled, bool showFeedback = true)
        {
            try
            {
                LaunchAtLogin.SetEnabled(enabled);
                Preferences.LaunchAtLogin = enabled;
                SavePreferences();
                if (showFeedback)
                {
                    ShowToast(enabled ? "🚀 已开启开机自动启动" : "已关闭开机自动启动");
                }
                return true;
            }
            catch (Exception ex)
            {
                Preferences.LaunchAtLogin = LaunchAtLogin.IsCurrentlyRegistered();
                SavePreferences();
                if (showFeedback)
                {
                    ShowToast($"配置开机自启动失败：{ex.Message}");
                }
                return false;
            }
        }

        public void ReconcileLaunchAtLoginOnStartup()
        {
            if (Preferences.LaunchAtLogin)
            {
                LaunchAtLogin.ReconcileOnStartup(preferenceEnabled: true);
            }
            else if (LaunchAtLogin.IsCurrentlyRegistered())
            {
                Preferences.LaunchAtLogin = true;
                SavePreferences();
            }
        }

        public string ExportPortableBackupJson() =>
            WorkspaceBackupAndCollisionEngine.ExportBackupJson(Preferences, ResearchWorks, _now);

        public (int ImportedWorks, int ImportedWatches) ImportPortableBackupJson(string json)
        {
            var res = WorkspaceBackupAndCollisionEngine.ImportBackupJson(json, Preferences, ResearchWorks);
            _service.SaveJson(Preferences, "user_preferences.json");
            PersistWorksAndRecompute();
            ShowToast($"✅ 已恢复 {res.ImportedWorkCount} 项科研工作与 {res.ImportedWatchCount} 项新关注");
            return res;
        }

        public void OpenQuickAddRevision(
            TrackedDisplayItem? item = null,
            string? appendToWorkId = null,
            DateTimeOffset? overrideEventDate = null)
        {
            EditingExistingWorkMetadataId = null;
            EditingWorkIdForNewEvent = appendToWorkId;
            PrefilledEventDate = overrideEventDate;
            if (!string.IsNullOrEmpty(appendToWorkId) &&
                ResearchWorks.FirstOrDefault(w => w.Id == appendToWorkId) is { } targetWork)
            {
                PrefilledRevisionVenue = item?.Abbr ?? targetWork.CurrentVenueAbbr;
                PrefilledRevisionDomain = item?.Domain ?? targetWork.Domain;
                PrefilledRevisionRank = item?.Rank ?? targetWork.CurrentRank;
                PrefilledTargetDeadline = item?.TargetDate ?? overrideEventDate;
            }
            else if (item != null)
            {
                if (item.WorkProject != null)
                {
                    EditingWorkIdForNewEvent = item.WorkProject.Id;
                    PrefilledRevisionVenue = item.WorkProject.CurrentVenueAbbr;
                    PrefilledRevisionDomain = item.WorkProject.Domain;
                    PrefilledRevisionRank = item.WorkProject.CurrentRank;
                    PrefilledTargetDeadline = overrideEventDate ?? item.WorkProject.NextDeadline;
                }
                else
                {
                    PrefilledRevisionVenue = item.Abbr;
                    PrefilledRevisionDomain = item.Domain;
                    PrefilledRevisionRank = item.Rank;
                    PrefilledTargetDeadline = item.TargetDate ?? overrideEventDate;
                }
            }
            else
            {
                var nearest = OverviewItems.FirstOrDefault(x => x.Category != TrackedCategory.PersonalRevision)
                              ?? ConferenceItems.FirstOrDefault(x => x.Rank == CCFRank.A)
                              ?? ConferenceItems.FirstOrDefault();
                if (nearest != null)
                {
                    PrefilledRevisionVenue = nearest.Abbr;
                    PrefilledRevisionDomain = nearest.Domain;
                    PrefilledRevisionRank = nearest.Rank;
                    PrefilledTargetDeadline = overrideEventDate ?? nearest.TargetDate;
                }
                else
                {
                    var fallbackDom = DomainAndRankExtensions.AllDomains.FirstOrDefault(d => Preferences.EnabledDomains.Contains(d));
                    var rep = fallbackDom.RepresentativeVenueAbbr();
                    PrefilledRevisionVenue = rep;
                    PrefilledRevisionDomain = fallbackDom;
                    PrefilledRevisionRank = CCFRank.A;
                    PrefilledTargetDeadline = overrideEventDate ?? SuggestedDeadline(rep);
                }
            }

            IsExpanded = true;
            IsShowingDomainPopover = false;
            IsShowingSettings = false;
            IsShowingAddRevision = true;
        }

        // Academic Pulse Calendar State & Linkage

        public CalendarViewSnapshot CurrentCalendarSnapshot(TimeZoneInfo? localTz = null)
        {
            return AcademicCalendarEngine.BuildSnapshot(
                _calendarYear,
                _calendarMonth,
                _selectedCalendarDay,
                _calendarScope,
                Preferences.WatchedVenueKeys,
                _unfilteredConferences,
                _unfilteredNotifications,
                _unfilteredSpecialIssues,
                OverviewItems,
                ResearchWorks,
                _now,
                localTz);
        }

        public TrackedDisplayItem? ResolveDisplayItemById(string? id)
        {
            if (string.IsNullOrWhiteSpace(id)) return null;
            return _unfilteredActiveWorks
                .Concat(_unfilteredArchivedWorks)
                .Concat(_unfilteredConferences)
                .Concat(_unfilteredNotifications)
                .Concat(_unfilteredSpecialIssues)
                .Concat(_unfilteredJournals)
                .FirstOrDefault(x => x.Id == id);
        }

        public void OpenCalendarView(
            CalendarScopeFilter? scope = null,
            DateTimeOffset? focusDate = null,
            TrackedDisplayItem? pinLinkedItem = null)
        {
            if (scope != null)
            {
                _calendarScope = scope.Value;
            }
            _isExpanded = true;
            _isShowingDomainPopover = false;
            _isShowingSettings = false;
            _isShowingAddRevision = false;
            _isShowingCalendarView = true;

            if (focusDate != null)
            {
                var key = CalendarDayKey.FromDate(focusDate.Value);
                _calendarYear = key.Year;
                _calendarMonth = key.Month;
                _selectedCalendarDay = key;
            }
            else
            {
                AutoFocusNearestCalendarEntryIfMonthEmpty();
            }

            if (pinLinkedItem != null)
            {
                _pinnedItem = pinLinkedItem;
                NotifyChanged(nameof(PinnedItem));
                NotifyChanged(nameof(InspectedItem));
            }
            NotifyChanged(nameof(IsShowingCalendarView));
        }

        public void CloseCalendarView()
        {
            IsShowingCalendarView = false;
        }

        public void ToggleCalendarView()
        {
            if (_isShowingCalendarView) CloseCalendarView();
            else OpenCalendarView();
        }

        public void SetCalendarScope(CalendarScopeFilter scope)
        {
            _calendarScope = scope;
            AutoFocusNearestCalendarEntryIfMonthEmpty();
            NotifyChanged(nameof(CalendarScope));
        }

        public void StepCalendarMonth(int delta)
        {
            _calendarSlideDirection = delta >= 0 ? 1 : -1;
            var nextYm = AcademicCalendarEngine.StepMonth(_calendarYear, _calendarMonth, delta);
            _calendarYear = nextYm.Year;
            _calendarMonth = nextYm.Month;

            var today = CalendarDayKey.FromDate(_now);
            if (today.Year == nextYm.Year && today.Month == nextYm.Month)
            {
                _selectedCalendarDay = today;
            }
            else
            {
                var snap = CurrentCalendarSnapshot();
                _selectedCalendarDay = snap.MonthEntries.Count > 0
                    ? snap.MonthEntries[0].DayKey
                    : new CalendarDayKey(nextYm.Year, nextYm.Month, 1);
            }
            NotifyChanged(nameof(CalendarYear));
            NotifyChanged(nameof(CalendarMonth));
            NotifyChanged(nameof(SelectedCalendarDay));
        }

        public void JumpCalendarToToday()
        {
            var today = CalendarDayKey.FromDate(_now);
            if (today.Year != _calendarYear || today.Month != _calendarMonth)
            {
                _calendarSlideDirection = (today.Year * 12 + today.Month) >= (_calendarYear * 12 + _calendarMonth) ? 1 : -1;
            }
            _calendarYear = today.Year;
            _calendarMonth = today.Month;
            _selectedCalendarDay = today;
            NotifyChanged(nameof(CalendarYear));
            NotifyChanged(nameof(CalendarMonth));
            NotifyChanged(nameof(SelectedCalendarDay));
        }

        public TrackedDisplayItem? MoveKeyboardSelection(int delta)
        {
            if (delta == 0) return InspectedItem;
            if (_isShowingCalendarView)
            {
                var navigable = CurrentCalendarSnapshot().MonthEntries
                    .Select(e => (Entry: e, Item: ResolveDisplayItemById(e.LinkedDisplayItemId)))
                    .Where(x => x.Item != null)
                    .Select(x => (x.Entry, Item: x.Item!))
                    .ToList();
                if (navigable.Count == 0) return null;
                var curId = InspectedItem?.Id;
                var curIdx = navigable.FindIndex(x => x.Item.Id == curId && x.Entry.DayKey == _selectedCalendarDay);
                if (curIdx < 0) curIdx = navigable.FindIndex(x => x.Item.Id == curId);
                var nextIdx = curIdx >= 0
                    ? (curIdx + delta + navigable.Count) % navigable.Count
                    : (delta > 0 ? 0 : navigable.Count - 1);
                var target = navigable[nextIdx];
                _selectedCalendarDay = target.Entry.DayKey;
                PinnedItem = target.Item;
                HoveredItem = target.Item;
                NotifyChanged(nameof(SelectedCalendarDay));
                return target.Item;
            }

            var visiblePool = new List<TrackedDisplayItem>();
            var seenIds = new HashSet<string>();
            var isSearching = !string.IsNullOrWhiteSpace(_searchText) && !QuickCommandParser.IsCommandInput(_searchText);

            foreach (var sec in DomainAndRankExtensions.AllSections)
            {
                if (!ExpandedSections.Contains(sec)) continue;
                var rawItems = sec switch
                {
                    SidebarSection.Overview => OverviewItems,
                    SidebarSection.Notifications => NotificationItems,
                    SidebarSection.Conferences => ConferenceItems,
                    SidebarSection.Journals => _journalSubTab == 0 ? SpecialIssueItems : CoreJournalItems,
                    SidebarSection.Revisions => _showArchivedWorks
                        ? PersonalRevisionItems.Concat(ArchivedWorkItems).ToList()
                        : PersonalRevisionItems,
                    _ => new List<TrackedDisplayItem>()
                };
                var capped = (ShowAllItemsInSections.Contains(sec) || isSearching)
                    ? rawItems
                    : rawItems.Take(6);
                foreach (var item in capped)
                {
                    if (seenIds.Add(item.Id)) visiblePool.Add(item);
                }
            }

            if (visiblePool.Count == 0) return null;
            var currentId = InspectedItem?.Id;
            var currentIndex = visiblePool.FindIndex(x => x.Id == currentId);
            var nextIndex = currentIndex >= 0
                ? (currentIndex + delta + visiblePool.Count) % visiblePool.Count
                : (delta > 0 ? 0 : visiblePool.Count - 1);
            var chosen = visiblePool[nextIndex];
            PinnedItem = chosen;
            HoveredItem = chosen;
            return chosen;
        }

        public void JumpCalendarToNearestEntry()
        {
            var snap = CurrentCalendarSnapshot();
            var target = AcademicCalendarEngine.NearestFocusEntry(snap.AllEntries, _now);
            if (target == null)
            {
                JumpCalendarToToday();
                return;
            }
            SelectCalendarEntry(target);
        }

        public void SelectCalendarDay(CalendarDayKey dayKey, bool autoPinFirstEntry = true)
        {
            _calendarYear = dayKey.Year;
            _calendarMonth = dayKey.Month;
            _selectedCalendarDay = dayKey;
            if (autoPinFirstEntry)
            {
                var snap = CurrentCalendarSnapshot();
                if (snap.SelectedDayEntries.Count > 0 &&
                    ResolveDisplayItemById(snap.SelectedDayEntries[0].LinkedDisplayItemId) is { } resolved)
                {
                    _pinnedItem = resolved;
                    NotifyChanged(nameof(PinnedItem));
                    NotifyChanged(nameof(InspectedItem));
                }
            }
            NotifyChanged(nameof(CalendarYear));
            NotifyChanged(nameof(CalendarMonth));
            NotifyChanged(nameof(SelectedCalendarDay));
        }

        public void SelectCalendarEntry(CalendarEventEntry entry)
        {
            _calendarYear = entry.DayKey.Year;
            _calendarMonth = entry.DayKey.Month;
            _selectedCalendarDay = entry.DayKey;
            if (ResolveDisplayItemById(entry.LinkedDisplayItemId) is { } resolved)
            {
                _pinnedItem = resolved;
                NotifyChanged(nameof(PinnedItem));
                NotifyChanged(nameof(InspectedItem));
            }
            NotifyChanged(nameof(CalendarYear));
            NotifyChanged(nameof(CalendarMonth));
            NotifyChanged(nameof(SelectedCalendarDay));
        }

        private void AutoFocusNearestCalendarEntryIfMonthEmpty()
        {
            var snap = CurrentCalendarSnapshot();
            if (snap.MonthEntries.Count > 0) return;
            var target = AcademicCalendarEngine.NearestFocusEntry(snap.AllEntries, _now);
            if (target == null) return;
            _calendarYear = target.DayKey.Year;
            _calendarMonth = target.DayKey.Month;
            _selectedCalendarDay = target.DayKey;
        }

        public void MarkAllDiffNoticesRead()
        {
            foreach (var d in DiffNotices) d.IsRead = true;
            _service.SaveJson(DiffNotices, "feed_diffs.json");
            NotifyChanged(nameof(DiffNotices));
            NotifyChanged(nameof(UnreadDiffCount));
        }

        public async Task RefreshRemoteFeedsAsync(bool silent = false)
        {
            if (_isSyncing) return;
            _isSyncing = true;
            NotifyChanged(nameof(IsSyncing));

            try
            {
                var (updated, newDiffs, isFirstHydration) = await _service.FetchRemoteUpdatesAsync(
                    _snapshot,
                    Preferences.WatchedVenueKeys,
                    Preferences.EnabledDomains);

                _snapshot = updated;
                _lastSyncDate = DateTimeOffset.Now;
                _service.SaveJson(new SyncStatusRecord { LastSyncDate = _lastSyncDate }, "sync_status.json");
                if (newDiffs.Count > 0 && !isFirstHydration)
                {
                    DiffNotices.InsertRange(0, newDiffs);
                    _service.SaveJson(DiffNotices, "feed_diffs.json");
                    foreach (var notice in newDiffs.Take(2))
                    {
                        SystemNotificationRequested?.Invoke($"PaperPulse 动态更新 · {notice.VenueTitle}", notice.Summary);
                    }
                }
                RecomputeAll();
                if (!silent)
                {
                    ShowToast(newDiffs.Count == 0 || isFirstHydration
                        ? "已同步最新 CCF 会议与期刊特刊数据"
                        : $"发现 {newDiffs.Count} 条最新截稿/特刊变更");
                }
            }
            finally
            {
                _isSyncing = false;
                NotifyChanged(nameof(IsSyncing));
            }
        }

        public void TickClock()
        {
            var tickNow = DateTimeOffset.Now;
            if (ActiveSprint != null)
            {
                _now = tickNow;
                if (tickNow.ToUnixTimeSeconds() % 5 == 0)
                {
                    RefreshSprintPdfStatus();
                }
                if (tickNow.ToUnixTimeSeconds() % 30 == 0)
                {
                    RecomputeAll();
                }
                else
                {
                    NotifyChanged(nameof(Now));
                }
            }
            else if ((tickNow - _now).TotalSeconds >= 30)
            {
                RecomputeAll();
            }

            EvaluateDueReminders(tickNow);
        }

        private void EvaluateDueReminders(DateTimeOffset now)
        {
            if (!Preferences.NotifyAllWatchedAndRevisions) return;

            var thresholdsHours = Preferences.ReminderLeadDays.Select(d => d * 24).ToList();
            if (!thresholdsHours.Contains(3)) thresholdsHours.Add(3);

            foreach (var item in AllWatchedAndPersonalTargets)
            {
                if (item.TargetDate == null) continue;
                var remHours = (item.TargetDate.Value - now).TotalHours;
                if (remHours <= 0) continue;

                foreach (var th in thresholdsHours)
                {
                    if (Math.Abs(remHours - th) <= 0.02)
                    {
                        var token = $"{item.Id}:{th}h";
                        if (_firedReminderTokens.Add(token))
                        {
                            var leadDesc = th >= 24 ? $"{th / 24} 天" : $"{th} 小时";
                            var tzLabel = DeadlineTimeEngine.LocalTimeZoneLabel(item.TargetDate.Value);
                            var yearSuffix = !string.IsNullOrWhiteSpace(item.YearLabel) ? $" {item.YearLabel}" : "";
                            SystemNotificationRequested?.Invoke(
                                $"[{item.Rank.BadgeText()}] {item.Abbr}{yearSuffix} · {item.MilestoneKind.Label()}",
                                $"距离{item.MilestoneKind.Label()}仅剩 {leadDesc}（{tzLabel} {DeadlineTimeEngine.FormatLocalDeadline(item.TargetDate.Value)}）");
                        }
                    }
                }
            }
        }

        public void DismissToast()
        {
            _undoGeneration++;
            _canUndoDelete = false;
            _deletedWorksUndoSnapshot = null;
            _deletedPinnedWorkId = null;
            _deletedActiveSprintSnapshot = null;
            _toastMessage = null;
            NotifyChanged(nameof(CanUndoDelete));
            NotifyChanged(nameof(ToastMessage));
        }

        private async void ArmUndoSnapshot(
            List<ResearchWorkProject> prevWorks,
            string? prevPinWorkId,
            string message,
            ActiveSprintConfig? prevSprint = null)
        {
            var gen = ++_undoGeneration;
            _deletedWorksUndoSnapshot = prevWorks;
            _deletedPinnedWorkId = prevPinWorkId;
            _deletedActiveSprintSnapshot = prevSprint;
            _canUndoDelete = true;
            _toastMessage = message;
            NotifyChanged(nameof(CanUndoDelete));
            NotifyChanged(nameof(ToastMessage));

            await Task.Delay(6500);
            if (_undoGeneration == gen)
            {
                _canUndoDelete = false;
                _deletedWorksUndoSnapshot = null;
                _deletedPinnedWorkId = null;
                _deletedActiveSprintSnapshot = null;
                if (_toastMessage == message) _toastMessage = null;
                NotifyChanged(nameof(CanUndoDelete));
                NotifyChanged(nameof(ToastMessage));
            }
        }

        public async void ShowToast(string text)
        {
            _undoGeneration++;
            _canUndoDelete = false;
            _deletedWorksUndoSnapshot = null;
            _deletedPinnedWorkId = null;
            _deletedActiveSprintSnapshot = null;
            _toastMessage = text;
            NotifyChanged(nameof(CanUndoDelete));
            NotifyChanged(nameof(ToastMessage));
            await Task.Delay(2800);
            if (_toastMessage == text && !_canUndoDelete)
            {
                _toastMessage = null;
                NotifyChanged(nameof(ToastMessage));
            }
        }

        public void RecomputeAll()
        {
            _now = DateTimeOffset.Now;
            var (allSubs, allNotifs) = DeadlineTimeEngine.ResolveConferenceItems(
                _snapshot.Conferences,
                _snapshot.AcceptanceMap,
                _now);

            var allSis = new List<TrackedDisplayItem>();
            var siByJournal = new Dictionary<string, List<SpecialIssueNotice>>(StringComparer.OrdinalIgnoreCase);

            foreach (var si in _snapshot.SpecialIssues)
            {
                var ddl = DeadlineTimeEngine.ParseDeadlineDate(si.Deadline, si.Timezone);
                if (ddl == null || ddl.Value <= _now) continue;

                if (!siByJournal.TryGetValue(si.JournalAbbr, out var jList))
                {
                    jList = new List<SpecialIssueNotice>();
                    siByJournal[si.JournalAbbr] = jList;
                }
                jList.Add(si);

                allSis.Add(new TrackedDisplayItem
                {
                    Id = si.Id,
                    WatchKey = $"si:{si.Id}",
                    Category = TrackedCategory.SpecialIssueAndJF,
                    Abbr = si.JournalAbbr,
                    FullName = si.Title,
                    Domain = si.Domain,
                    Rank = si.CcfRank,
                    MilestoneKind = si.MilestoneKind,
                    RoundComment = si.Source,
                    TargetDate = ddl,
                    RawTimezone = si.Timezone,
                    Link = si.Url,
                    CfpLink = si.Url,
                    Publisher = si.Source,
                    JournalFirstNote = si.MilestoneKind == MilestoneKind.JournalFirst ? si.Title : null,
                    IsExtended = si.IsExtended,
                    OpenSpecialIssues = new List<SpecialIssueNotice> { si }
                });
            }
            allSis.Sort((a, b) => Nullable.Compare(a.TargetDate, b.TargetDate));

            var allJournals = _snapshot.Journals.Select(j =>
            {
                var matchingSis = siByJournal.TryGetValue(j.Abbr, out var list) ? list : new List<SpecialIssueNotice>();
                var nearestSiDate = matchingSis
                    .Select(s => DeadlineTimeEngine.ParseDeadlineDate(s.Deadline, s.Timezone))
                    .Where(d => d != null)
                    .Min();
                return new TrackedDisplayItem
                {
                    Id = j.Id,
                    WatchKey = $"journal:{j.Abbr}",
                    Category = TrackedCategory.CoreJournal,
                    Abbr = j.Abbr,
                    FullName = j.Title,
                    Domain = j.Domain,
                    Rank = j.CcfRank,
                    MilestoneKind = matchingSis.Count == 0 ? MilestoneKind.RollingJournal : MilestoneKind.SpecialIssue,
                    RoundComment = j.Cycle,
                    TargetDate = nearestSiDate,
                    RawTimezone = matchingSis.FirstOrDefault()?.Timezone,
                    Link = j.Url,
                    CfpLink = string.IsNullOrWhiteSpace(j.CfpUrl) ? j.Url : j.CfpUrl,
                    Publisher = j.Publisher,
                    JournalFirstNote = j.JournalFirst,
                    CycleNote = j.Cycle,
                    IsExtended = matchingSis.Any(s => s.IsExtended),
                    OpenSpecialIssues = matchingSis
                };
            }).ToList();

            static TrackedDisplayItem BuildWorkItem(ResearchWorkProject work) => new TrackedDisplayItem
            {
                Id = $"work-{work.Id}",
                WatchKey = $"work:{work.Id}",
                Category = TrackedCategory.PersonalRevision,
                Abbr = work.CurrentVenueAbbr,
                FullName = work.Title,
                Domain = work.Domain,
                Rank = work.CurrentRank,
                MilestoneKind = MilestoneKind.PersonalRevision,
                RoundComment = work.IsArchived ? $"已归档 · {work.CurrentStatusText}" : work.CurrentStatusText,
                TargetDate = work.IsArchived ? null : work.NextDeadline,
                RawTimezone = TimeZoneInfo.Local.Id,
                Link = "https://ccfddl.com/",
                JournalFirstNote = work.LatestEvent?.Note,
                CycleNote = work.VenueTrailSummary,
                WorkProject = work
            };

            var sortedActiveWorks = ResearchWorks
                .Where(w => !w.IsArchived)
                .OrderBy(w => w.NextDeadline == null ? 1 : 0)
                .ThenBy(w => w.NextDeadline ?? DateTimeOffset.MaxValue)
                .ThenByDescending(w => w.LatestEvent?.Timestamp ?? w.CreatedAt)
                .Select(BuildWorkItem)
                .ToList();

            var sortedArchivedWorks = ResearchWorks
                .Where(w => w.IsArchived)
                .OrderByDescending(w => w.LatestEvent?.Timestamp ?? w.CreatedAt)
                .Select(BuildWorkItem)
                .ToList();

            _unfilteredConferences = allSubs;
            _unfilteredNotifications = allNotifs;
            _unfilteredSpecialIssues = allSis;
            _unfilteredJournals = allJournals;
            _unfilteredActiveWorks = sortedActiveWorks;
            _unfilteredArchivedWorks = sortedArchivedWorks;

            // Domain-Neutral Autocomplete Catalog
            var bestByUpper = new Dictionary<string, VenueCatalogEntry>(StringComparer.OrdinalIgnoreCase);
            void RegisterSuggestion(string abbr, CCFDomain dom, CCFRank r)
            {
                if (bestByUpper.TryGetValue(abbr, out var existing))
                {
                    var newEnabled = Preferences.EnabledDomains.Contains(dom);
                    var oldEnabled = Preferences.EnabledDomains.Contains(existing.Domain);
                    if ((newEnabled && !oldEnabled) || (newEnabled == oldEnabled && r < existing.Rank))
                    {
                        bestByUpper[abbr] = new VenueCatalogEntry { Abbr = abbr, Domain = dom, Rank = r };
                    }
                }
                else
                {
                    bestByUpper[abbr] = new VenueCatalogEntry { Abbr = abbr, Domain = dom, Rank = r };
                }
            }

            foreach (var c in _snapshot.Conferences)
            {
                if (DomainAndRankExtensions.TryParseDomain(c.Sub, out var dom))
                {
                    var r = DomainAndRankExtensions.ParseRank(c.Rank?.Ccf, CCFRank.N);
                    if (r != CCFRank.N) RegisterSuggestion(c.Title, dom, r);
                }
            }
            foreach (var j in _snapshot.Journals.Where(j => j.CcfRank != CCFRank.N))
            {
                RegisterSuggestion(j.Abbr, j.Domain, j.CcfRank);
            }

            AllVenueSuggestions = bestByUpper.Values
                .OrderBy(v => v.Rank)
                .ThenBy(v => v.Abbr, StringComparer.OrdinalIgnoreCase)
                .ToList();

            var query = _searchText.Trim().ToLowerInvariant();
            var filterBySearch = query.Length > 0 && !QuickCommandParser.IsCommandInput(query);

            bool MatchesFilter(TrackedDisplayItem item, bool ignoreDomainRankForPersonal = false)
            {
                if (!ignoreDomainRankForPersonal)
                {
                    if (!Preferences.EnabledDomains.Contains(item.Domain) ||
                        !Preferences.EnabledRanks.Contains(item.Rank))
                    {
                        return false;
                    }
                }
                if (!filterBySearch) return true;

                if (item.Abbr.ToLowerInvariant().Contains(query) ||
                    item.FullName.ToLowerInvariant().Contains(query) ||
                    item.Domain.ShortName().ToLowerInvariant().Contains(query) ||
                    item.Domain.FullName().ToLowerInvariant().Contains(query) ||
                    string.Equals(item.Domain.ToString(), query, StringComparison.OrdinalIgnoreCase) ||
                    item.MilestoneKind.Label().ToLowerInvariant().Contains(query) ||
                    (item.YearLabel?.ToLowerInvariant().Contains(query) ?? false) ||
                    (item.Place?.ToLowerInvariant().Contains(query) ?? false) ||
                    (item.RoundComment?.ToLowerInvariant().Contains(query) ?? false) ||
                    (item.CycleNote?.ToLowerInvariant().Contains(query) ?? false) ||
                    (item.Publisher?.ToLowerInvariant().Contains(query) ?? false))
                {
                    return true;
                }

                if (item.WorkProject != null)
                {
                    return item.WorkProject.Events.Any(ev =>
                        ev.VenueAbbr.ToLowerInvariant().Contains(query) ||
                        ev.Note.ToLowerInvariant().Contains(query) ||
                        (ev.ManuscriptId?.ToLowerInvariant().Contains(query) ?? false));
                }

                return false;
            }

            ConferenceItems = SortChronologicallyNeutral(allSubs.Where(x => MatchesFilter(x)));
            NotificationItems = SortChronologicallyNeutral(allNotifs.Where(x => MatchesFilter(x)));
            SpecialIssueItems = SortChronologicallyNeutral(allSis.Where(x => MatchesFilter(x)));
            PersonalRevisionItems = sortedActiveWorks.Where(x => MatchesFilter(x, ignoreDomainRankForPersonal: true)).ToList();
            ArchivedWorkItems = sortedArchivedWorks.Where(x => MatchesFilter(x, ignoreDomainRankForPersonal: true)).ToList();

            CoreJournalItems = allJournals
                .Where(x => MatchesFilter(x))
                .OrderByDescending(IsWatched)
                .ThenByDescending(x => x.OpenSpecialIssues.Count > 0)
                .ThenBy(x => x.Rank)
                .ThenBy(x => x.Abbr, StringComparer.OrdinalIgnoreCase)
                .ToList();

            var overviewPool = new List<TrackedDisplayItem>();
            var seenIds = new HashSet<string>();

            foreach (var rev in PersonalRevisionItems)
            {
                if (rev.TargetDate != null && seenIds.Add(rev.Id)) overviewPool.Add(rev);
            }

            foreach (var item in ConferenceItems.Concat(NotificationItems).Concat(SpecialIssueItems))
            {
                var within21d = item.TargetDate != null && (item.TargetDate.Value - _now).TotalDays <= 21.0;
                if ((IsWatched(item) || within21d) && seenIds.Add(item.Id))
                {
                    overviewPool.Add(item);
                }
            }

            OverviewItems = overviewPool
                .OrderByDescending(x => x.Category == TrackedCategory.PersonalRevision)
                .ThenByDescending(IsWatched)
                .ThenBy(x => x.TargetDate ?? DateTimeOffset.MaxValue)
                .ThenBy(x => x.Rank)
                .Take(25)
                .ToList();

            if (_pinnedItem != null)
            {
                var allUnfiltered = sortedActiveWorks
                    .Concat(sortedArchivedWorks)
                    .Concat(allSubs)
                    .Concat(allNotifs)
                    .Concat(allSis)
                    .Concat(allJournals);
                var refreshed = allUnfiltered.FirstOrDefault(x => x.Id == _pinnedItem.Id);
                if (refreshed != null)
                {
                    _pinnedItem = refreshed;
                }
                else if (_pinnedItem.Category == TrackedCategory.ConferenceSubmission &&
                         allNotifs.FirstOrDefault(x => x.WatchKey == _pinnedItem.WatchKey) is { } transitioned)
                {
                    _pinnedItem = transitioned;
                }
                else
                {
                    _pinnedItem = null;
                }
            }

            NotifyChanged(string.Empty);
        }

        private List<TrackedDisplayItem> SortChronologicallyNeutral(IEnumerable<TrackedDisplayItem> items) =>
            items
                .OrderBy(x => x.TargetDate ?? DateTimeOffset.MaxValue)
                .ThenByDescending(IsWatched)
                .ThenBy(x => x.Rank)
                .ThenBy(x => x.Abbr, StringComparer.OrdinalIgnoreCase)
                .ToList();

        private void PersistWorksAndRecompute()
        {
            _service.SaveJson(ResearchWorks, "research_works.json");
            RecomputeAll();
        }

        private static string? NullIfBlank(string? s) =>
            string.IsNullOrWhiteSpace(s) ? null : s.Trim();

        private void NotifyChanged([CallerMemberName] string? propName = null) =>
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(propName));
    }
}
