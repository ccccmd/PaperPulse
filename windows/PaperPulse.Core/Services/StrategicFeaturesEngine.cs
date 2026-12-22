using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using PaperPulse.Core.Models;

namespace PaperPulse.Core.Services
{
    public sealed class SprintChecklistItem
    {
        public string Id { get; set; } = string.Empty;
        public string Title { get; set; } = string.Empty;
        public bool IsDone { get; set; }

        public static List<SprintChecklistItem> CreateDefaultConferenceChecklist() => new List<SprintChecklistItem>
        {
            new SprintChecklistItem { Id = "abs", Title = "Abstract 摘要占坑与作者顺序锁定" },
            new SprintChecklistItem { Id = "anon", Title = "双盲匿名自检（Git 仓库 / 致谢 / PDF 元数据）" },
            new SprintChecklistItem { Id = "page", Title = "正文与参考文献页数合规核对" },
            new SprintChecklistItem { Id = "art", Title = "开源代码 / 匿名复现材料链接有效性" },
            new SprintChecklistItem { Id = "upload", Title = "投稿系统终版 PDF 字体嵌入确认" }
        };
    }

    public sealed class ActiveSprintConfig
    {
        public string TargetWatchKey { get; set; } = string.Empty;
        public string? TargetItemId { get; set; }
        public string TargetDisplayTitle { get; set; } = string.Empty;
        public List<SprintChecklistItem> Checklist { get; set; } = SprintChecklistItem.CreateDefaultConferenceChecklist();
        public string? LinkedPdfPath { get; set; }
        public int PageLimit { get; set; } = 10;

        [JsonIgnore]
        public int CompletedCount => Checklist.Count(c => c.IsDone);

        public ActiveSprintConfig Clone() => new ActiveSprintConfig
        {
            TargetWatchKey = TargetWatchKey,
            TargetItemId = TargetItemId,
            TargetDisplayTitle = TargetDisplayTitle,
            LinkedPdfPath = LinkedPdfPath,
            PageLimit = PageLimit,
            Checklist = Checklist.Select(c => new SprintChecklistItem
            {
                Id = c.Id,
                Title = c.Title,
                IsDone = c.IsDone
            }).ToList()
        };
    }

    public sealed class LocalPdfPageStatus
    {
        public string FileName { get; init; } = string.Empty;
        public int CurrentPageCount { get; init; }
        public int PageLimit { get; init; }
        public DateTimeOffset? LastModified { get; init; }

        public bool IsOverLimit => CurrentPageCount > PageLimit;

        public string SummaryText => IsOverLimit
            ? $"{CurrentPageCount}/{PageLimit}页 · 超{CurrentPageCount - PageLimit}页"
            : $"{CurrentPageCount}/{PageLimit}页 · 合规";
    }

    public static class LocalPdfPageInspector
    {
        private static readonly Regex LeafPageRegex = new Regex(@"/Type\s*/Page\b(?!s)", RegexOptions.Compiled);
        private static readonly Regex PagesCatalogCountForward = new Regex(@"/Type\s*/Pages\b[^>]*?/Count\s+(\d+)", RegexOptions.Compiled | RegexOptions.Singleline);
        private static readonly Regex PagesCatalogCountReverse = new Regex(@"/Count\s+(\d+)[^>]*?/Type\s*/Pages\b", RegexOptions.Compiled | RegexOptions.Singleline);

        public static LocalPdfPageStatus? Inspect(string? pdfPath, int pageLimit)
        {
            if (string.IsNullOrWhiteSpace(pdfPath) || !File.Exists(pdfPath))
            {
                return null;
            }
            try
            {
                var info = new FileInfo(pdfPath);
                // Read raw bytes as Latin1 to inspect PDF object dictionaries without external dependencies
                var bytes = File.ReadAllBytes(pdfPath);
                var raw = Encoding.Latin1.GetString(bytes);

                var pageCount = 0;
                var maxCatalogCount = 0;
                foreach (Match m in PagesCatalogCountForward.Matches(raw))
                {
                    if (int.TryParse(m.Groups[1].Value, out var c) && c > maxCatalogCount) maxCatalogCount = c;
                }
                foreach (Match m in PagesCatalogCountReverse.Matches(raw))
                {
                    if (int.TryParse(m.Groups[1].Value, out var c) && c > maxCatalogCount) maxCatalogCount = c;
                }

                if (maxCatalogCount > 0)
                {
                    pageCount = maxCatalogCount;
                }
                else
                {
                    pageCount = LeafPageRegex.Matches(raw).Count;
                }

                if (pageCount <= 0) return null;

                return new LocalPdfPageStatus
                {
                    FileName = info.Name,
                    CurrentPageCount = pageCount,
                    PageLimit = Math.Max(1, pageLimit),
                    LastModified = new DateTimeOffset(info.LastWriteTimeUtc, TimeSpan.Zero)
                };
            }
            catch
            {
                return null;
            }
        }
    }

    public sealed class RelayRecommendation
    {
        public string Id { get; init; } = string.Empty;
        public string TargetItemId { get; init; } = string.Empty;
        public string Abbr { get; init; } = string.Empty;
        public CCFRank Rank { get; init; }
        public string MilestoneLabel { get; init; } = string.Empty;
        public int? GapDaysAfterDecision { get; init; }
        public DateTimeOffset? TargetDate { get; init; }

        public string GapTagText => GapDaysAfterDecision.HasValue
            ? $"放榜后 +{GapDaysAfterDecision.Value}天"
            : "随时无缝转投";
    }

    public static class ResubmissionRelayEngine
    {
        public static (string AnchorLabel, List<RelayRecommendation> Relays) RecommendRelayTargets(
            TrackedDisplayItem source,
            IEnumerable<TrackedDisplayItem> conferencePool,
            IEnumerable<TrackedDisplayItem> specialIssuePool,
            IEnumerable<TrackedDisplayItem> journalPool)
        {
            if (source.Category != TrackedCategory.ConferenceSubmission &&
                source.Category != TrackedCategory.NotificationAndRebuttal)
            {
                return ("", new List<RelayRecommendation>());
            }

            var decisionStageDate = source.Stages.FirstOrDefault(s => s.Kind == MilestoneKind.DecisionNotification)?.Date;
            DateTimeOffset anchorDate;
            string anchorDesc;

            if (decisionStageDate != null &&
                (source.Category == TrackedCategory.NotificationAndRebuttal ||
                 decisionStageDate.Value > (source.TargetDate ?? DateTimeOffset.MinValue)))
            {
                anchorDate = decisionStageDate.Value;
                anchorDesc = $"{source.Abbr} {anchorDate.ToLocalTime():MM/dd} 放榜后接力";
            }
            else if (source.TargetDate != null)
            {
                anchorDate = source.TargetDate.Value.AddDays(75);
                anchorDesc = "预估审稿周期后接力";
            }
            else
            {
                return ("", new List<RelayRecommendation>());
            }

            var bestByWatchKey = new Dictionary<string, RelayRecommendation>(StringComparer.OrdinalIgnoreCase);

            foreach (var cand in conferencePool.Concat(specialIssuePool))
            {
                if (cand.Domain != source.Domain ||
                    string.Equals(cand.WatchKey, source.WatchKey, StringComparison.OrdinalIgnoreCase) ||
                    cand.TargetDate == null)
                {
                    continue;
                }

                var gapDaysDouble = (cand.TargetDate.Value - anchorDate).TotalDays;
                if (gapDaysDouble < 8.0 || gapDaysDouble > 110.0) continue;
                if (source.Rank == CCFRank.A && cand.Rank == CCFRank.C) continue;

                var gapDays = (int)Math.Round(gapDaysDouble);
                var conciseAbbr = cand.Abbr.Contains('/') ? "Journal-First" : cand.Abbr;
                var rec = new RelayRecommendation
                {
                    Id = $"relay-{cand.Id}",
                    TargetItemId = cand.Id,
                    Abbr = conciseAbbr,
                    Rank = cand.Rank,
                    MilestoneLabel = cand.MilestoneKind.Label(),
                    GapDaysAfterDecision = gapDays,
                    TargetDate = cand.TargetDate
                };

                if (!bestByWatchKey.TryGetValue(cand.WatchKey, out var existing) ||
                    (rec.GapDaysAfterDecision ?? 999) < (existing.GapDaysAfterDecision ?? 999))
                {
                    bestByWatchKey[cand.WatchKey] = rec;
                }
            }

            var topRelays = bestByWatchKey.Values
                .OrderBy(r => r.Rank)
                .ThenBy(r => r.GapDaysAfterDecision ?? 999)
                .Take(2)
                .ToList();

            var topJournal = journalPool
                .Where(j => j.Domain == source.Domain &&
                            j.Rank <= CCFRank.B &&
                            !topRelays.Any(r => string.Equals(r.Abbr, j.Abbr, StringComparison.OrdinalIgnoreCase)))
                .OrderBy(j => j.Rank)
                .ThenBy(j => j.Abbr, StringComparer.OrdinalIgnoreCase)
                .FirstOrDefault();

            if (topJournal != null)
            {
                topRelays.Add(new RelayRecommendation
                {
                    Id = $"relay-j-{topJournal.Id}",
                    TargetItemId = topJournal.Id,
                    Abbr = topJournal.Abbr,
                    Rank = topJournal.Rank,
                    MilestoneLabel = !string.IsNullOrWhiteSpace(topJournal.JournalFirstNote) ? "Journal-First 顶刊" : "常年滚动顶刊",
                    GapDaysAfterDecision = null,
                    TargetDate = null
                });
            }

            return (anchorDesc, topRelays);
        }
    }

    public sealed class VenueCatalogEntry
    {
        public string Abbr { get; init; } = string.Empty;
        public CCFDomain Domain { get; init; }
        public CCFRank Rank { get; init; }
    }

    public sealed class ParsedQuickCommand
    {
        public string VenueAbbr { get; init; } = string.Empty;
        public CCFDomain Domain { get; init; }
        public CCFRank Rank { get; init; }
        public string StageLabel { get; init; } = string.Empty;
        public SubmissionEventKind EventKind { get; init; }
        public DateTimeOffset Deadline { get; init; }
        public string Note { get; init; } = string.Empty;

        public string PreviewDescription =>
            $"回车创建：[{Rank.BadgeText()}] {VenueAbbr} · {StageLabel} · 截止 {Deadline.ToLocalTime():yyyy-MM-dd}";
    }

    public static class QuickCommandParser
    {
        public static bool IsCommandInput(string? raw)
        {
            if (string.IsNullOrWhiteSpace(raw)) return false;
            var t = raw.TrimStart();
            return t.StartsWith("+", StringComparison.Ordinal) || t.StartsWith("/", StringComparison.Ordinal);
        }

        public static ParsedQuickCommand? Parse(
            string? raw,
            IReadOnlyList<VenueCatalogEntry> venueCatalog,
            DateTimeOffset now)
        {
            if (string.IsNullOrWhiteSpace(raw)) return null;
            var trimmed = raw.Trim();
            if (!trimmed.StartsWith("+", StringComparison.Ordinal) && !trimmed.StartsWith("/", StringComparison.Ordinal))
            {
                return null;
            }

            trimmed = trimmed.Substring(1).Trim();
            if (trimmed.Length == 0) return null;

            var tokens = trimmed.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
            if (tokens.Length == 0) return null;

            var rawVenue = tokens[0];
            var rawLower = rawVenue.ToLowerInvariant();

            // 1. Exact full match FIRST across entire catalog
            var exactMatch = venueCatalog
                .Where(v => string.Equals(v.Abbr, rawVenue, StringComparison.OrdinalIgnoreCase))
                .OrderBy(v => v.Rank)
                .FirstOrDefault();

            // 2. Parenthesized alias token match (e.g. "+ emse" -> "ESE (EMSE)", "+ jcscw" -> "CSCW (JCSCW)")
            var aliasMatch = exactMatch != null
                ? null
                : venueCatalog.FirstOrDefault(entry =>
                {
                    var parts = Regex.Split(entry.Abbr.ToLowerInvariant(), @"[^a-z0-9\-&]+")
                        .Where(s => s.Length > 0);
                    return parts.Contains(rawLower);
                });

            // 3. Prefix match ONLY if neither exact nor alias matched
            var prefixMatch = (exactMatch != null || aliasMatch != null)
                ? null
                : venueCatalog
                    .Where(v => v.Abbr.StartsWith(rawVenue, StringComparison.OrdinalIgnoreCase))
                    .OrderBy(v => v.Rank)
                    .ThenBy(v => v.Abbr.Length)
                    .FirstOrDefault();

            var matched = exactMatch ?? aliasMatch ?? prefixMatch;
            var finalAbbr = matched?.Abbr ?? rawVenue.ToUpperInvariant();
            var finalDomain = matched?.Domain ?? CCFDomain.MX;
            var finalRank = matched?.Rank ?? CCFRank.A;

            var stage = "Major Revision (R1)";
            var eventKind = SubmissionEventKind.MajorRevision;
            DateTimeOffset? parsedDate = null;
            var noteParts = new List<string>();

            for (var i = 1; i < tokens.Length; i++)
            {
                var token = tokens[i];
                var lower = token.ToLowerInvariant();
                if (lower is "r1" or "major" or "大修")
                {
                    stage = "Major Revision (R1)";
                    eventKind = SubmissionEventKind.MajorRevision;
                }
                else if (lower is "r2" or "minor" or "小修")
                {
                    stage = "Minor Revision (R2)";
                    eventKind = SubmissionEventKind.MinorRevision;
                }
                else if (lower is "cr" or "camera" or "camera-ready" or "终稿")
                {
                    stage = "Camera Ready 终稿";
                    eventKind = SubmissionEventKind.Accepted;
                }
                else if (lower is "ae" or "artifact")
                {
                    stage = "Artifact Evaluation";
                    eventKind = SubmissionEventKind.Accepted;
                }
                else if (lower is "si" or "特刊")
                {
                    stage = "Journal 特刊投稿";
                    eventKind = SubmissionEventKind.Drafting;
                }
                else if (lower is "sub" or "submit" or "draft" or "投稿" or "拟投")
                {
                    stage = "论文投递截稿";
                    eventKind = SubmissionEventKind.Drafting;
                }
                else if (lower is "abs" or "abstract" or "摘要")
                {
                    stage = "摘要占坑截止";
                    eventKind = SubmissionEventKind.AbstractRegistered;
                }
                else if (lower is "reb" or "rebuttal")
                {
                    stage = "Rebuttal 提交截止";
                    eventKind = SubmissionEventKind.Submitted;
                }
                else if (parsedDate == null && TryParseRelativeOffset(lower, now, out var relDate))
                {
                    parsedDate = relDate;
                }
                else if (parsedDate == null && DeadlineTimeEngine.ParseDeadlineDate(token, TimeZoneInfo.Local.Id) is { } absDate)
                {
                    parsedDate = absDate;
                }
                else
                {
                    noteParts.Add(token);
                }
            }

            var defaultDays = eventKind.DefaultFollowUpDays();
            var finalDate = parsedDate
                ?? (TryParseRelativeOffset($"{defaultDays}d", now, out var defaultRel) ? defaultRel : now.AddDays(defaultDays));
            return new ParsedQuickCommand
            {
                VenueAbbr = finalAbbr,
                Domain = finalDomain,
                Rank = finalRank,
                StageLabel = stage,
                EventKind = eventKind,
                Deadline = finalDate,
                Note = string.Join(" ", noteParts)
            };
        }

        private static bool TryParseRelativeOffset(string token, DateTimeOffset now, out DateTimeOffset result)
        {
            result = default;
            var clean = token.StartsWith("+", StringComparison.Ordinal) ? token.Substring(1) : token;
            if (clean.EndsWith("d", StringComparison.Ordinal) || clean.EndsWith("天", StringComparison.Ordinal))
            {
                var numStr = clean.Replace("d", "").Replace("天", "");
                if (int.TryParse(numStr, NumberStyles.Integer, CultureInfo.InvariantCulture, out var days) &&
                    days > 0 && days <= 730)
                {
                    var localTarget = now.ToLocalTime().AddDays(days);
                    result = new DateTimeOffset(localTarget.Year, localTarget.Month, localTarget.Day, 23, 59, 59, localTarget.Offset);
                    return true;
                }
            }
            if (clean.EndsWith("w", StringComparison.Ordinal) || clean.EndsWith("周", StringComparison.Ordinal))
            {
                var numStr = clean.Replace("w", "").Replace("周", "");
                if (int.TryParse(numStr, NumberStyles.Integer, CultureInfo.InvariantCulture, out var weeks) &&
                    weeks > 0 && weeks <= 104)
                {
                    return TryParseRelativeOffset($"{weeks * 7}d", now, out result);
                }
            }
            return false;
        }
    }
}
