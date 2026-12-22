using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using PaperPulse.Core.Models;

namespace PaperPulse.Core.Services
{
    public static class DeadlineTimeEngine
    {
        private static readonly TimeZoneInfo AoETimeZone =
            TimeZoneInfo.CreateCustomTimeZone("AoE", TimeSpan.FromHours(-12), "Anywhere on Earth", "AoE");

        // Maps common academic CFP timezone abbreviations to (IANA ID, Windows Registry ID) pairs
        private static readonly Dictionary<string, (string Iana, string Windows)> TimezoneAliases =
            new Dictionary<string, (string, string)>(StringComparer.OrdinalIgnoreCase)
            {
                ["PT"] = ("America/Los_Angeles", "Pacific Standard Time"),
                ["PST"] = ("America/Los_Angeles", "Pacific Standard Time"),
                ["PDT"] = ("America/Los_Angeles", "Pacific Standard Time"),
                ["ET"] = ("America/New_York", "Eastern Standard Time"),
                ["EST"] = ("America/New_York", "Eastern Standard Time"),
                ["EDT"] = ("America/New_York", "Eastern Standard Time"),
                ["CT"] = ("America/Chicago", "Central Standard Time"),
                ["CST"] = ("America/Chicago", "Central Standard Time"),
                ["CDT"] = ("America/Chicago", "Central Standard Time"),
                ["MT"] = ("America/Denver", "Mountain Standard Time"),
                ["MST"] = ("America/Denver", "Mountain Standard Time"),
                ["MDT"] = ("America/Denver", "Mountain Standard Time"),
                ["CET"] = ("Europe/Berlin", "W. Europe Standard Time"),
                ["CEST"] = ("Europe/Berlin", "W. Europe Standard Time"),
                ["BST"] = ("Europe/London", "GMT Standard Time"),
                ["JST"] = ("Asia/Tokyo", "Tokyo Standard Time"),
                ["KST"] = ("Asia/Seoul", "Korea Standard Time")
            };

        public static TimeZoneInfo ParseTimeZone(string? raw)
        {
            if (string.IsNullOrWhiteSpace(raw))
            {
                return AoETimeZone;
            }
            var cleaned = raw.Trim();
            if (string.Equals(cleaned, "AoE", StringComparison.OrdinalIgnoreCase))
            {
                return AoETimeZone;
            }
            var upper = cleaned.ToUpperInvariant();
            if (upper == "UTC" || upper == "GMT" || upper == "Z")
            {
                return TimeZoneInfo.Utc;
            }

            if (TimezoneAliases.TryGetValue(upper, out var mapped))
            {
                if (TryFindSystemTimeZone(mapped.Iana, out var tzIana)) return tzIana!;
                if (TryFindSystemTimeZone(mapped.Windows, out var tzWin)) return tzWin!;
            }

            if (upper.StartsWith("UTC", StringComparison.Ordinal) || upper.StartsWith("GMT", StringComparison.Ordinal))
            {
                var offsetStr = upper.Substring(3).Trim();
                if (offsetStr.Length == 0)
                {
                    return TimeZoneInfo.Utc;
                }

                // 1. UTC+08:00 / UTC-05:30
                var colonParts = offsetStr.Split(':');
                if (colonParts.Length == 2 &&
                    int.TryParse(colonParts[0], NumberStyles.Integer, CultureInfo.InvariantCulture, out var ch) &&
                    int.TryParse(colonParts[1], NumberStyles.Integer, CultureInfo.InvariantCulture, out var cm) &&
                    Math.Abs(ch) <= 14 && cm >= 0 && cm < 60)
                {
                    var sign = (ch < 0 || offsetStr.StartsWith("-", StringComparison.Ordinal)) ? -1 : 1;
                    var span = TimeSpan.FromMinutes(sign * (Math.Abs(ch) * 60 + cm));
                    return TimeZoneInfo.CreateCustomTimeZone(upper, span, upper, upper);
                }

                // 2. UTC+0800 / UTC-0500
                if (offsetStr.Length == 5 && (offsetStr[0] == '+' || offsetStr[0] == '-'))
                {
                    var sign = offsetStr[0] == '-' ? -1 : 1;
                    var digits = offsetStr.Substring(1);
                    if (digits.All(char.IsDigit) &&
                        int.TryParse(digits.Substring(0, 2), out var dh) &&
                        int.TryParse(digits.Substring(2, 2), out var dm) &&
                        dh <= 14 && dm < 60)
                    {
                        var span = TimeSpan.FromMinutes(sign * (dh * 60 + dm));
                        return TimeZoneInfo.CreateCustomTimeZone(upper, span, upper, upper);
                    }
                }

                // 3. UTC+8 / UTC-12 / UTC+5.5
                if (double.TryParse(offsetStr, NumberStyles.Float, CultureInfo.InvariantCulture, out var hours) &&
                    Math.Abs(hours) <= 14.0)
                {
                    var secs = (int)Math.Round(hours * 3600.0);
                    var span = TimeSpan.FromSeconds(secs);
                    return TimeZoneInfo.CreateCustomTimeZone(upper, span, upper, upper);
                }
            }

            if (string.Equals(cleaned, TimeZoneInfo.Local.Id, StringComparison.OrdinalIgnoreCase))
            {
                return TimeZoneInfo.Local;
            }
            if (TryFindSystemTimeZone(cleaned, out var found))
            {
                return found!;
            }

            return AoETimeZone;
        }

        private static bool TryFindSystemTimeZone(string id, out TimeZoneInfo? tz)
        {
            try
            {
                tz = TimeZoneInfo.FindSystemTimeZoneById(id);
                return true;
            }
            catch
            {
                tz = null;
                return false;
            }
        }

        public static DateTimeOffset? ParseDeadlineDate(string? raw, string? timezone)
        {
            if (string.IsNullOrWhiteSpace(raw)) return null;
            var text = raw.Trim();
            if (string.Equals(text, "TBD", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(text, "N/A", StringComparison.OrdinalIgnoreCase))
            {
                return null;
            }

            var tz = ParseTimeZone(timezone);
            var normalized = (!text.Contains(' ') && !text.Contains('T') && !text.Contains('t'))
                ? $"{text} 23:59:59"
                : text;
            var parts = normalized.Split(new[] { ' ', 'T', 't' }, StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length < 2) return null;

            var dParts = parts[0].Split('-');
            var tParts = parts[1].Split(':');
            if (dParts.Length != 3 || tParts.Length < 2) return null;

            if (!int.TryParse(dParts[0], out var year) || year < 1970 || year > 2100 ||
                !int.TryParse(dParts[1], out var month) || month < 1 || month > 12 ||
                !int.TryParse(dParts[2], out var day) || day < 1 || day > 31 ||
                !int.TryParse(tParts[0], out var hour) || hour < 0 || hour > 23 ||
                !int.TryParse(tParts[1], out var minute) || minute < 0 || minute > 59)
            {
                return null;
            }

            var second = 59;
            if (tParts.Length >= 3)
            {
                var secText = tParts[2].Length > 2 ? tParts[2].Substring(0, 2) : tParts[2];
                if (int.TryParse(secText, out var parsedSec))
                {
                    second = Math.Clamp(parsedSec, 0, 59);
                }
            }

            try
            {
                var unspecified = new DateTime(year, month, day, hour, minute, second, DateTimeKind.Unspecified);
                var offset = tz.GetUtcOffset(unspecified);
                return new DateTimeOffset(unspecified, offset);
            }
            catch
            {
                return null;
            }
        }

        public static string LocalTimeZoneLabel(DateTimeOffset target, TimeZoneInfo? localTimeZone = null)
        {
            var tz = localTimeZone ?? TimeZoneInfo.Local;
            var converted = TimeZoneInfo.ConvertTime(target, tz);
            if (converted.Offset == TimeSpan.FromHours(8))
            {
                return "北京时间";
            }
            var totalHours = converted.Offset.TotalHours;
            var sign = totalHours >= 0 ? "+" : "";
            return $"本地时间 (UTC{sign}{totalHours:0.#})";
        }

        public static string FormatLocalDeadline(DateTimeOffset date, TimeZoneInfo? localTimeZone = null)
        {
            var tz = localTimeZone ?? TimeZoneInfo.Local;
            var converted = TimeZoneInfo.ConvertTime(date, tz);
            return converted.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture);
        }

        public static string FormatCompactCountdown(DateTimeOffset target, DateTimeOffset now)
        {
            var diffSecs = (long)(target - now).TotalSeconds;
            if (diffSecs <= 0) return "已截止";

            var days = diffSecs / 86400;
            var hours = (diffSecs % 86400) / 3600;
            var mins = (diffSecs % 3600) / 60;

            if (days >= 30) return $"{days}天";
            if (days >= 1) return $"{days}天{hours:D2}时";
            if (hours >= 1) return $"{hours}时{mins:D2}分";
            return $"{Math.Max(1, mins)}分钟";
        }

        public static (string Primary, string Unit) FormatHeroCountdown(DateTimeOffset target, DateTimeOffset now)
        {
            var diffSecs = (long)(target - now).TotalSeconds;
            if (diffSecs <= 0) return ("已截止", "");

            var days = diffSecs / 86400;
            var hours = (diffSecs % 86400) / 3600;
            var mins = (diffSecs % 3600) / 60;

            if (days >= 1) return ($"{days}", $"天 {hours:D2} 小时");
            if (hours >= 1) return ($"{hours}", $"小时 {mins:D2} 分");
            return ($"{Math.Max(1, mins)}", "分钟");
        }

        public static string FormatSprintPrecisionCountdown(DateTimeOffset target, DateTimeOffset now)
        {
            var diffSecs = Math.Max(0L, (long)(target - now).TotalSeconds);
            var days = diffSecs / 86400;
            var hours = (diffSecs % 86400) / 3600;
            var mins = (diffSecs % 3600) / 60;
            var secs = diffSecs % 60;
            return days > 0
                ? $"{days}d {hours:D2}:{mins:D2}:{secs:D2}"
                : $"{hours:D2}:{mins:D2}:{secs:D2}";
        }

        public static bool IsUrgent(DateTimeOffset? target, DateTimeOffset now)
        {
            if (target == null) return false;
            var rem = (target.Value - now).TotalSeconds;
            return rem > 0 && rem <= 7 * 86400;
        }

        public static bool HasHardAbstractLockWarning(TrackedDisplayItem item, DateTimeOffset now)
        {
            var absStage = item.Stages.FirstOrDefault(s => s.Kind == MilestoneKind.AbstractDeadline);
            var paperStage = item.Stages.FirstOrDefault(s => s.Kind == MilestoneKind.PaperDeadline);
            if (absStage?.Date == null || paperStage?.Date == null) return false;
            if (absStage.Date.Value >= paperStage.Date.Value) return false;
            var rem = (absStage.Date.Value - now).TotalSeconds;
            return rem > 0 && rem <= 96 * 3600;
        }

        public static (double Progress, string MicroText) AmbientRingProgress(DateTimeOffset target, DateTimeOffset now)
        {
            var rem = (target - now).TotalSeconds;
            if (rem <= 0) return (1.0, "0h");
            var windowSpan = 30.0 * 86400.0;
            var prog = Math.Clamp(1.0 - (rem / windowSpan), 0.10, 1.0);
            var days = (int)(rem / 86400);
            var hours = (int)(rem / 3600);
            var text = days >= 1 ? $"{days}d" : $"{Math.Max(1, hours)}h";
            return (prog, text);
        }

        public static (List<TrackedDisplayItem> Submissions, List<TrackedDisplayItem> Notifications) ResolveConferenceItems(
            IEnumerable<RawConferenceVenue> venues,
            IReadOnlyDictionary<string, List<AcceptanceYearPoint>> acceptanceMap,
            DateTimeOffset now)
        {
            var submissions = new List<TrackedDisplayItem>();
            var notifications = new List<TrackedDisplayItem>();

            foreach (var venue in venues)
            {
                if (!DomainAndRankExtensions.TryParseDomain(venue.Sub, out var domain)) continue;
                var rank = DomainAndRankExtensions.ParseRank(venue.Rank?.Ccf, CCFRank.N);
                if (rank == CCFRank.N) continue;

                List<AcceptanceYearPoint> accHistory;
                if (!acceptanceMap.TryGetValue(venue.NormalizedAcceptanceKey, out accHistory!) &&
                    !acceptanceMap.TryGetValue(venue.Title.ToUpperInvariant(), out accHistory!))
                {
                    accHistory = new List<AcceptanceYearPoint>();
                }

                var candidateConfs = venue.Confs
                    .OrderBy(c => c.Year)
                    .TakeLast(3)
                    .ToList();

                var seenSubEpochs = new HashSet<long>();
                var seenNotifEpochs = new HashSet<long>();

                foreach (var edition in candidateConfs)
                {
                    if (edition.Timeline == null || edition.Timeline.Count == 0) continue;
                    var tz = edition.Timezone;
                    var isMultiRound = edition.Timeline.Count > 1;

                    for (var idx = 0; idx < edition.Timeline.Count; idx++)
                    {
                        var node = edition.Timeline[idx];
                        var rawAbsDate = ParseDeadlineDate(node.AbstractDeadline, tz);
                        var paperDate = ParseDeadlineDate(node.Deadline, tz);
                        var absDate = (rawAbsDate != null && paperDate != null && rawAbsDate.Value == paperDate.Value)
                            ? null
                            : rawAbsDate;
                        var rebDate = ParseDeadlineDate(node.RebuttalDeadline, tz);
                        var decDate = ParseDeadlineDate(node.DecisionDeadline, tz);

                        var roundNote = !string.IsNullOrWhiteSpace(node.Comment)
                            ? node.Comment!.Trim()
                            : (isMultiRound ? $"Round {idx + 1}" : null);

                        // 1. Upcoming submission milestone
                        MilestoneKind? activeSubKind = null;
                        DateTimeOffset? activeSubDate = null;
                        if (absDate != null && absDate.Value > now && paperDate != null && paperDate.Value > now && absDate.Value < paperDate.Value)
                        {
                            activeSubKind = MilestoneKind.AbstractDeadline;
                            activeSubDate = absDate;
                        }
                        else if (paperDate != null && paperDate.Value > now)
                        {
                            activeSubKind = MilestoneKind.PaperDeadline;
                            activeSubDate = paperDate;
                        }
                        else if (absDate != null && absDate.Value > now)
                        {
                            activeSubKind = MilestoneKind.AbstractDeadline;
                            activeSubDate = absDate;
                        }

                        if (activeSubKind != null && activeSubDate != null)
                        {
                            var epoch = activeSubDate.Value.ToUnixTimeSeconds();
                            if (seenSubEpochs.Add(epoch))
                            {
                                var stages = BuildStages(absDate, paperDate, rebDate, decDate, activeSubKind.Value, now);
                                submissions.Add(new TrackedDisplayItem
                                {
                                    Id = $"conf-sub-{venue.Sub}-{edition.Id}-{idx}",
                                    WatchKey = $"conf:{venue.Sub}:{venue.Title}",
                                    Category = TrackedCategory.ConferenceSubmission,
                                    Abbr = venue.Title,
                                    FullName = string.IsNullOrWhiteSpace(venue.Description) ? venue.Title : venue.Description!,
                                    YearLabel = edition.Year.ToString(CultureInfo.InvariantCulture),
                                    Domain = domain,
                                    Rank = rank,
                                    CoreRank = NonN(venue.Rank?.Core),
                                    ThcplRank = NonN(venue.Rank?.Thcpl),
                                    MilestoneKind = activeSubKind.Value,
                                    RoundComment = roundNote,
                                    TargetDate = activeSubDate,
                                    RawTimezone = string.IsNullOrWhiteSpace(tz) ? "AoE" : tz,
                                    Place = edition.Place,
                                    DateRangeText = edition.Date,
                                    Link = string.IsNullOrWhiteSpace(edition.Link) ? "https://ccfddl.com/" : edition.Link!,
                                    CfpLink = edition.Link,
                                    IsExtended = node.Comment?.Contains("extend", StringComparison.OrdinalIgnoreCase) ?? false,
                                    Stages = stages,
                                    AcceptanceHistory = accHistory
                                });
                            }
                        }

                        // 2. Post-submission Rebuttal / Decision Notification (ONLY when an actual submission cutoff exists and has passed!)
                        var subCutoff = paperDate ?? rawAbsDate;
                        var paperPassed = subCutoff != null && subCutoff.Value <= now;
                        MilestoneKind? activeNotifKind = null;
                        DateTimeOffset? activeNotifDate = null;

                        if (rebDate != null && rebDate.Value > now && paperPassed)
                        {
                            activeNotifKind = MilestoneKind.RebuttalDeadline;
                            activeNotifDate = rebDate;
                        }
                        else if (decDate != null && decDate.Value > now && paperPassed)
                        {
                            activeNotifKind = MilestoneKind.DecisionNotification;
                            activeNotifDate = decDate;
                        }

                        if (activeNotifKind != null && activeNotifDate != null)
                        {
                            var epoch = activeNotifDate.Value.ToUnixTimeSeconds();
                            if (seenNotifEpochs.Add(epoch))
                            {
                                var stages = BuildStages(absDate, paperDate, rebDate, decDate, activeNotifKind.Value, now);
                                notifications.Add(new TrackedDisplayItem
                                {
                                    Id = $"conf-notif-{venue.Sub}-{edition.Id}-{idx}",
                                    WatchKey = $"conf:{venue.Sub}:{venue.Title}",
                                    Category = TrackedCategory.NotificationAndRebuttal,
                                    Abbr = venue.Title,
                                    FullName = string.IsNullOrWhiteSpace(venue.Description) ? venue.Title : venue.Description!,
                                    YearLabel = edition.Year.ToString(CultureInfo.InvariantCulture),
                                    Domain = domain,
                                    Rank = rank,
                                    CoreRank = NonN(venue.Rank?.Core),
                                    ThcplRank = NonN(venue.Rank?.Thcpl),
                                    MilestoneKind = activeNotifKind.Value,
                                    RoundComment = roundNote,
                                    TargetDate = activeNotifDate,
                                    RawTimezone = string.IsNullOrWhiteSpace(tz) ? "AoE" : tz,
                                    Place = edition.Place,
                                    DateRangeText = edition.Date,
                                    Link = string.IsNullOrWhiteSpace(edition.Link) ? "https://ccfddl.com/" : edition.Link!,
                                    CfpLink = edition.Link,
                                    Stages = stages,
                                    AcceptanceHistory = accHistory
                                });
                            }
                        }
                    }
                }
            }

            submissions.Sort((a, b) => Nullable.Compare(a.TargetDate, b.TargetDate));
            notifications.Sort((a, b) => Nullable.Compare(a.TargetDate, b.TargetDate));
            return (submissions, notifications);
        }

        private static string? NonN(string? val) =>
            string.IsNullOrWhiteSpace(val) || val == "N" ? null : val;

        private static List<LifecycleStagePoint> BuildStages(
            DateTimeOffset? absDate,
            DateTimeOffset? paperDate,
            DateTimeOffset? rebDate,
            DateTimeOffset? decDate,
            MilestoneKind activeKind,
            DateTimeOffset now)
        {
            var result = new List<LifecycleStagePoint>();
            if (absDate != null)
            {
                result.Add(new LifecycleStagePoint
                {
                    Id = "abs",
                    Kind = MilestoneKind.AbstractDeadline,
                    Label = "摘要",
                    Date = absDate,
                    IsCompleted = absDate.Value <= now,
                    IsCurrent = activeKind == MilestoneKind.AbstractDeadline
                });
            }
            if (paperDate != null)
            {
                result.Add(new LifecycleStagePoint
                {
                    Id = "paper",
                    Kind = MilestoneKind.PaperDeadline,
                    Label = "全文",
                    Date = paperDate,
                    IsCompleted = paperDate.Value <= now,
                    IsCurrent = activeKind == MilestoneKind.PaperDeadline
                });
            }
            if (rebDate != null)
            {
                result.Add(new LifecycleStagePoint
                {
                    Id = "reb",
                    Kind = MilestoneKind.RebuttalDeadline,
                    Label = "Rebuttal",
                    Date = rebDate,
                    IsCompleted = rebDate.Value <= now,
                    IsCurrent = activeKind == MilestoneKind.RebuttalDeadline
                });
            }
            if (decDate != null)
            {
                result.Add(new LifecycleStagePoint
                {
                    Id = "dec",
                    Kind = MilestoneKind.DecisionNotification,
                    Label = "放榜",
                    Date = decDate,
                    IsCompleted = decDate.Value <= now,
                    IsCurrent = activeKind == MilestoneKind.DecisionNotification
                });
            }
            return result;
        }
    }
}
