using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using PaperPulse.Core.Models;

namespace PaperPulse.Core.Services
{
    public enum CalendarScopeFilter
    {
        All,
        WatchedVenues,
        PersonalSubmissions
    }

    public enum CalendarEntryKind
    {
        WatchedAbstract,
        WatchedPaper,
        WatchedRebuttal,
        WatchedDecision,
        WatchedSpecialIssue,
        PersonalHistoryMilestone,
        PersonalAcceptedMilestone,
        PersonalUpcomingDeadline
    }

    public static class CalendarExtensions
    {
        public static string Title(this CalendarScopeFilter scope) => scope switch
        {
            CalendarScopeFilter.All => "全部脉搏",
            CalendarScopeFilter.WatchedVenues => "关注会议",
            CalendarScopeFilter.PersonalSubmissions => "我的投稿",
            _ => "全部脉搏"
        };

        public static bool IsPersonal(this CalendarEntryKind kind) =>
            kind == CalendarEntryKind.PersonalHistoryMilestone ||
            kind == CalendarEntryKind.PersonalAcceptedMilestone ||
            kind == CalendarEntryKind.PersonalUpcomingDeadline;
    }

    public readonly struct CalendarDayKey : IEquatable<CalendarDayKey>, IComparable<CalendarDayKey>
    {
        public int Year { get; }
        public int Month { get; }
        public int Day { get; }

        public CalendarDayKey(int year, int month, int day)
        {
            Year = year;
            Month = month;
            Day = day;
        }

        public static CalendarDayKey FromDate(DateTimeOffset dt, TimeZoneInfo? localTz = null)
        {
            var tz = localTz ?? TimeZoneInfo.Local;
            var conv = TimeZoneInfo.ConvertTime(dt, tz);
            return new CalendarDayKey(conv.Year, conv.Month, conv.Day);
        }

        public DateTime ToLocalDateTime(int hour = 12, int minute = 0) =>
            new DateTime(Year, Month, Math.Clamp(Day, 1, DateTime.DaysInMonth(Year, Month)), hour, minute, 0, DateTimeKind.Local);

        public string MonthTitle => $"{Year} 年 {Month} 月";
        public string ShortDateLabel => $"{Month:D2}月{Day:D2}日";

        public bool Equals(CalendarDayKey other) =>
            Year == other.Year && Month == other.Month && Day == other.Day;

        public override bool Equals(object? obj) => obj is CalendarDayKey other && Equals(other);
        public override int GetHashCode() => HashCode.Combine(Year, Month, Day);

        public int CompareTo(CalendarDayKey other)
        {
            var y = Year.CompareTo(other.Year);
            if (y != 0) return y;
            var m = Month.CompareTo(other.Month);
            return m != 0 ? m : Day.CompareTo(other.Day);
        }

        public static bool operator ==(CalendarDayKey left, CalendarDayKey right) => left.Equals(right);
        public static bool operator !=(CalendarDayKey left, CalendarDayKey right) => !left.Equals(right);
    }

    public sealed class CalendarEventEntry
    {
        public string Id { get; init; } = string.Empty;
        public CalendarDayKey DayKey { get; init; }
        public DateTimeOffset Timestamp { get; init; }
        public CalendarEntryKind Kind { get; init; }
        public string VenueAbbr { get; init; } = string.Empty;
        public string Title { get; init; } = string.Empty;
        public string BadgeLabel { get; init; } = string.Empty;
        public CCFRank Rank { get; init; }
        public CCFDomain Domain { get; init; }
        public string? LinkedDisplayItemId { get; init; }
        public bool IsUrgent { get; init; }
        public bool IsPast { get; init; }
        public bool IsPreviewFallback { get; init; }
    }

    public sealed class CalendarGridCell
    {
        public CalendarDayKey DayKey { get; init; }
        public bool IsCurrentMonth { get; init; }
        public bool IsToday { get; init; }
        public bool IsWeekend { get; init; }
        public List<CalendarEventEntry> Entries { get; init; } = new List<CalendarEventEntry>();

        public bool HasWatchedEntries => Entries.Any(e => !e.Kind.IsPersonal());
        public bool HasPersonalEntries => Entries.Any(e => e.Kind.IsPersonal());
        public bool HasAcceptedCelebration => Entries.Any(e => e.Kind == CalendarEntryKind.PersonalAcceptedMilestone);
        public bool HasUrgentDeadline => Entries.Any(e => e.IsUrgent && !e.IsPast);
    }

    public sealed class CalendarViewSnapshot
    {
        public int Year { get; init; }
        public int Month { get; init; }
        public CalendarDayKey SelectedDay { get; init; }
        public List<CalendarGridCell> Cells { get; init; } = new List<CalendarGridCell>();
        public List<CalendarEventEntry> AllEntries { get; init; } = new List<CalendarEventEntry>();
        public List<CalendarEventEntry> MonthEntries { get; init; } = new List<CalendarEventEntry>();
        public List<CalendarEventEntry> SelectedDayEntries { get; init; } = new List<CalendarEventEntry>();
        public int WatchedMonthCount { get; init; }
        public int PersonalMonthCount { get; init; }
        public bool UsingPreviewFallback { get; init; }

        public string MonthTitle => $"{Year} 年 {Month} 月";
    }

    public static class AcademicCalendarEngine
    {
        public static readonly string[] WeekdayHeaders = { "一", "二", "三", "四", "五", "六", "日" };

        public static (int Year, int Month) StepMonth(int year, int month, int delta)
        {
            var total = (year * 12 + (month - 1)) + delta;
            var newYear = total / 12;
            var newMonth = (total % 12) + 1;
            if (newMonth <= 0)
            {
                newMonth += 12;
                newYear -= 1;
            }
            return (newYear, newMonth);
        }

        public static (List<CalendarEventEntry> Entries, bool UsingPreviewFallback) BuildEntries(
            CalendarScopeFilter scope,
            IReadOnlySet<string> watchedVenueKeys,
            IReadOnlyList<TrackedDisplayItem> conferences,
            IReadOnlyList<TrackedDisplayItem> notifications,
            IReadOnlyList<TrackedDisplayItem> specialIssues,
            IReadOnlyList<TrackedDisplayItem> fallbackOverviewItems,
            IReadOnlyList<ResearchWorkProject> researchWorks,
            DateTimeOffset now,
            TimeZoneInfo? localTz = null)
        {
            var tz = localTz ?? TimeZoneInfo.Local;
            var results = new List<CalendarEventEntry>();
            var usedFallback = false;

            // 1. Watched Conferences (all 4 lifecycle stages) & Special Issues
            if (scope == CalendarScopeFilter.All || scope == CalendarScopeFilter.WatchedVenues)
            {
                var seenStageKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                var watchedConfs = conferences.Concat(notifications)
                    .Where(x => watchedVenueKeys.Contains(x.WatchKey))
                    .ToList();
                var watchedSis = specialIssues
                    .Where(x => watchedVenueKeys.Contains(x.WatchKey) || watchedVenueKeys.Contains($"journal:{x.Abbr}"))
                    .ToList();

                List<TrackedDisplayItem> confSource;
                if (watchedConfs.Count == 0 && watchedSis.Count == 0 && watchedVenueKeys.Count == 0)
                {
                    confSource = fallbackOverviewItems
                        .Where(x => x.Category != TrackedCategory.PersonalRevision)
                        .ToList();
                    usedFallback = confSource.Count > 0;
                }
                else
                {
                    confSource = watchedConfs;
                }

                foreach (var item in confSource)
                {
                    if (item.Stages.Count > 0)
                    {
                        foreach (var st in item.Stages)
                        {
                            if (st.Date == null) continue;
                            var stDate = st.Date.Value;
                            var epoch = stDate.ToUnixTimeSeconds();
                            var dedupKey = $"{item.WatchKey}|{st.Kind}|{epoch}";
                            if (!seenStageKeys.Add(dedupKey)) continue;

                            var entryKind = st.Kind switch
                            {
                                MilestoneKind.AbstractDeadline => CalendarEntryKind.WatchedAbstract,
                                MilestoneKind.PaperDeadline => CalendarEntryKind.WatchedPaper,
                                MilestoneKind.RebuttalDeadline => CalendarEntryKind.WatchedRebuttal,
                                MilestoneKind.DecisionNotification => CalendarEntryKind.WatchedDecision,
                                _ => CalendarEntryKind.WatchedPaper
                            };

                            var roundSuffix = string.IsNullOrWhiteSpace(item.RoundComment) ? "" : $" ({item.RoundComment})";
                            var yr = string.IsNullOrWhiteSpace(item.YearLabel) ? "" : $" {item.YearLabel}";
                            var isPast = stDate <= now;
                            var isUrgent = !isPast && (stDate - now).TotalSeconds <= 7 * 86400;

                            results.Add(new CalendarEventEntry
                            {
                                Id = $"cal-conf-{dedupKey}",
                                DayKey = CalendarDayKey.FromDate(stDate, tz),
                                Timestamp = stDate,
                                Kind = entryKind,
                                VenueAbbr = $"{item.Abbr}{yr}",
                                Title = $"{item.FullName}{roundSuffix}",
                                BadgeLabel = st.Kind.Label(),
                                Rank = item.Rank,
                                Domain = item.Domain,
                                LinkedDisplayItemId = item.Id,
                                IsUrgent = isUrgent,
                                IsPast = isPast,
                                IsPreviewFallback = usedFallback
                            });
                        }
                    }
                    else if (item.TargetDate is { } ddl)
                    {
                        var epoch = ddl.ToUnixTimeSeconds();
                        var dedupKey = $"{item.WatchKey}|{item.MilestoneKind}|{epoch}";
                        if (!seenStageKeys.Add(dedupKey)) continue;
                        var isPast = ddl <= now;
                        var isUrgent = !isPast && (ddl - now).TotalSeconds <= 7 * 86400;

                        results.Add(new CalendarEventEntry
                        {
                            Id = $"cal-item-{dedupKey}",
                            DayKey = CalendarDayKey.FromDate(ddl, tz),
                            Timestamp = ddl,
                            Kind = item.Category == TrackedCategory.SpecialIssueAndJF
                                ? CalendarEntryKind.WatchedSpecialIssue
                                : CalendarEntryKind.WatchedPaper,
                            VenueAbbr = item.Abbr,
                            Title = item.FullName,
                            BadgeLabel = item.MilestoneKind.Label(),
                            Rank = item.Rank,
                            Domain = item.Domain,
                            LinkedDisplayItemId = item.Id,
                            IsUrgent = isUrgent,
                            IsPast = isPast,
                            IsPreviewFallback = usedFallback
                        });
                    }
                }

                foreach (var si in watchedSis)
                {
                    if (si.TargetDate == null) continue;
                    var ddl = si.TargetDate.Value;
                    var epoch = ddl.ToUnixTimeSeconds();
                    var dedupKey = $"{si.WatchKey}|si|{epoch}";
                    if (!seenStageKeys.Add(dedupKey)) continue;
                    var isPast = ddl <= now;
                    var isUrgent = !isPast && (ddl - now).TotalSeconds <= 7 * 86400;

                    results.Add(new CalendarEventEntry
                    {
                        Id = $"cal-si-{si.Id}",
                        DayKey = CalendarDayKey.FromDate(ddl, tz),
                        Timestamp = ddl,
                        Kind = CalendarEntryKind.WatchedSpecialIssue,
                        VenueAbbr = si.Abbr,
                        Title = si.FullName,
                        BadgeLabel = si.MilestoneKind.Label(),
                        Rank = si.Rank,
                        Domain = si.Domain,
                        LinkedDisplayItemId = si.Id,
                        IsUrgent = isUrgent,
                        IsPast = isPast,
                        IsPreviewFallback = false
                    });
                }
            }

            // 2. Personal Research Work Submission History Milestones & Upcoming Deadlines
            if (scope == CalendarScopeFilter.All || scope == CalendarScopeFilter.PersonalSubmissions)
            {
                foreach (var work in researchWorks)
                {
                    var workItemId = $"work-{work.Id}";

                    foreach (var ev in work.ChronologicalEvents)
                    {
                        var kind = ev.Kind == SubmissionEventKind.Accepted
                            ? CalendarEntryKind.PersonalAcceptedMilestone
                            : CalendarEntryKind.PersonalHistoryMilestone;
                        var detailNote = string.IsNullOrWhiteSpace(ev.Note) ? work.Title : $"{work.Title} · {ev.Note}";

                        results.Add(new CalendarEventEntry
                        {
                            Id = $"cal-work-ev-{work.Id}-{ev.Id}",
                            DayKey = CalendarDayKey.FromDate(ev.Timestamp, tz),
                            Timestamp = ev.Timestamp,
                            Kind = kind,
                            VenueAbbr = ev.VenueAbbr,
                            Title = detailNote,
                            BadgeLabel = ev.Kind == SubmissionEventKind.Accepted ? "🎉 论文录用" : ev.Kind.Label(),
                            Rank = ev.Rank,
                            Domain = work.Domain,
                            LinkedDisplayItemId = workItemId,
                            IsUrgent = false,
                            IsPast = ev.Timestamp <= now,
                            IsPreviewFallback = false
                        });
                    }

                    if (!work.IsArchived && work.NextDeadline is { } nextDdl)
                    {
                        var isPast = nextDdl <= now;
                        var isUrgent = !isPast && (nextDdl - now).TotalSeconds <= 7 * 86400;

                        results.Add(new CalendarEventEntry
                        {
                            Id = $"cal-work-ddl-{work.Id}",
                            DayKey = CalendarDayKey.FromDate(nextDdl, tz),
                            Timestamp = nextDdl,
                            Kind = CalendarEntryKind.PersonalUpcomingDeadline,
                            VenueAbbr = work.CurrentVenueAbbr,
                            Title = work.Title,
                            BadgeLabel = $"{work.CurrentStatusText}截止",
                            Rank = work.CurrentRank,
                            Domain = work.Domain,
                            LinkedDisplayItemId = workItemId,
                            IsUrgent = isUrgent,
                            IsPast = isPast,
                            IsPreviewFallback = false
                        });
                    }
                }
            }

            results.Sort((a, b) =>
            {
                var c = a.Timestamp.CompareTo(b.Timestamp);
                return c != 0 ? c : string.CompareOrdinal(a.Id, b.Id);
            });
            return (results, usedFallback);
        }

        public static List<CalendarGridCell> BuildMonthGrid(
            int year,
            int month,
            IReadOnlyList<CalendarEventEntry> entries,
            DateTimeOffset now,
            TimeZoneInfo? localTz = null)
        {
            var tz = localTz ?? TimeZoneInfo.Local;
            var todayKey = CalendarDayKey.FromDate(now, tz);
            var byDay = new Dictionary<CalendarDayKey, List<CalendarEventEntry>>();
            foreach (var entry in entries)
            {
                if (!byDay.TryGetValue(entry.DayKey, out var list))
                {
                    list = new List<CalendarEventEntry>();
                    byDay[entry.DayKey] = list;
                }
                list.Add(entry);
            }

            var firstOfMonth = new DateTime(year, month, 1);
            // DayOfWeek: Sunday=0, Monday=1 ... Saturday=6 -> Monday-based 0..6
            var leadingCount = ((int)firstOfMonth.DayOfWeek + 6) % 7;
            var daysInMonth = DateTime.DaysInMonth(year, month);

            var prevYm = StepMonth(year, month, -1);
            var prevMonthDays = DateTime.DaysInMonth(prevYm.Year, prevYm.Month);
            var nextYm = StepMonth(year, month, 1);

            var cells = new List<CalendarGridCell>(42);

            for (var i = 0; i < leadingCount; i++)
            {
                var d = prevMonthDays - leadingCount + 1 + i;
                var key = new CalendarDayKey(prevYm.Year, prevYm.Month, d);
                var col = cells.Count % 7;
                cells.Add(new CalendarGridCell
                {
                    DayKey = key,
                    IsCurrentMonth = false,
                    IsToday = key == todayKey,
                    IsWeekend = col >= 5,
                    Entries = byDay.TryGetValue(key, out var list) ? list : new List<CalendarEventEntry>()
                });
            }

            for (var d = 1; d <= daysInMonth; d++)
            {
                var key = new CalendarDayKey(year, month, d);
                var col = cells.Count % 7;
                cells.Add(new CalendarGridCell
                {
                    DayKey = key,
                    IsCurrentMonth = true,
                    IsToday = key == todayKey,
                    IsWeekend = col >= 5,
                    Entries = byDay.TryGetValue(key, out var list) ? list : new List<CalendarEventEntry>()
                });
            }

            var nextDay = 1;
            while (cells.Count < 42)
            {
                var key = new CalendarDayKey(nextYm.Year, nextYm.Month, nextDay);
                var col = cells.Count % 7;
                cells.Add(new CalendarGridCell
                {
                    DayKey = key,
                    IsCurrentMonth = false,
                    IsToday = key == todayKey,
                    IsWeekend = col >= 5,
                    Entries = byDay.TryGetValue(key, out var list) ? list : new List<CalendarEventEntry>()
                });
                nextDay++;
            }

            return cells;
        }

        public static CalendarEventEntry? NearestFocusEntry(
            IReadOnlyList<CalendarEventEntry> entries,
            DateTimeOffset now)
        {
            var upcoming = entries.FirstOrDefault(e => e.Timestamp >= now);
            return upcoming ?? entries.LastOrDefault();
        }

        public static CalendarViewSnapshot BuildSnapshot(
            int year,
            int month,
            CalendarDayKey selectedDay,
            CalendarScopeFilter scope,
            IReadOnlySet<string> watchedVenueKeys,
            IReadOnlyList<TrackedDisplayItem> conferences,
            IReadOnlyList<TrackedDisplayItem> notifications,
            IReadOnlyList<TrackedDisplayItem> specialIssues,
            IReadOnlyList<TrackedDisplayItem> fallbackOverviewItems,
            IReadOnlyList<ResearchWorkProject> researchWorks,
            DateTimeOffset now,
            TimeZoneInfo? localTz = null)
        {
            var (allEntries, usingFallback) = BuildEntries(
                scope,
                watchedVenueKeys,
                conferences,
                notifications,
                specialIssues,
                fallbackOverviewItems,
                researchWorks,
                now,
                localTz);

            var cells = BuildMonthGrid(year, month, allEntries, now, localTz);
            var monthEntries = allEntries.Where(e => e.DayKey.Year == year && e.DayKey.Month == month).ToList();
            var selectedEntries = allEntries.Where(e => e.DayKey == selectedDay).ToList();

            return new CalendarViewSnapshot
            {
                Year = year,
                Month = month,
                SelectedDay = selectedDay,
                Cells = cells,
                AllEntries = allEntries,
                MonthEntries = monthEntries,
                SelectedDayEntries = selectedEntries,
                WatchedMonthCount = monthEntries.Count(e => !e.Kind.IsPersonal()),
                PersonalMonthCount = monthEntries.Count(e => e.Kind.IsPersonal()),
                UsingPreviewFallback = usingFallback
            };
        }
    }
}
