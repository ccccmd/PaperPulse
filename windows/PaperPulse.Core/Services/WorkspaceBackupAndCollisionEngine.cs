using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Serialization;
using PaperPulse.Core.Models;

namespace PaperPulse.Core.Services
{
    public sealed class DeadlineCollisionAlert
    {
        public string OtherItemId { get; init; } = string.Empty;
        public string OtherAbbr { get; init; } = string.Empty;
        public string OtherLabel { get; init; } = string.Empty;
        public CCFRank OtherRank { get; init; }
        public double GapHours { get; init; }
        public bool IsPersonalWork { get; init; }

        public string SummaryText
        {
            get
            {
                var absDays = (int)Math.Round(Math.Abs(GapHours) / 24.0);
                if (Math.Abs(GapHours) < 18.0)
                {
                    return $"与 {OtherAbbr} ({OtherLabel}) 同日撞期";
                }
                if (absDays <= 1)
                {
                    return $"与 {OtherAbbr} ({OtherLabel}) 仅隔 1 天";
                }
                return $"与 {OtherAbbr} ({OtherLabel}) 仅隔 {absDays} 天";
            }
        }
    }

    public sealed class PortableEventDto
    {
        [JsonPropertyName("id")]
        public string Id { get; set; } = string.Empty;

        [JsonPropertyName("kind")]
        public string Kind { get; set; } = "drafting";

        [JsonPropertyName("timestampISO")]
        public string TimestampIso { get; set; } = string.Empty;

        [JsonPropertyName("venueAbbr")]
        public string VenueAbbr { get; set; } = string.Empty;

        [JsonPropertyName("rank")]
        public string Rank { get; set; } = "A";

        [JsonPropertyName("manuscriptId")]
        public string? ManuscriptId { get; set; }

        [JsonPropertyName("reviewScores")]
        public string? ReviewScores { get; set; }

        [JsonPropertyName("note")]
        public string Note { get; set; } = string.Empty;
    }

    public sealed class PortableWorkDto
    {
        [JsonPropertyName("id")]
        public string Id { get; set; } = string.Empty;

        [JsonPropertyName("title")]
        public string Title { get; set; } = string.Empty;

        [JsonPropertyName("currentVenueAbbr")]
        public string CurrentVenueAbbr { get; set; } = string.Empty;

        [JsonPropertyName("domain")]
        public string Domain { get; set; } = "MX";

        [JsonPropertyName("currentRank")]
        public string CurrentRank { get; set; } = "A";

        [JsonPropertyName("nextDeadlineISO")]
        public string? NextDeadlineIso { get; set; }

        [JsonPropertyName("createdAtISO")]
        public string CreatedAtIso { get; set; } = string.Empty;

        [JsonPropertyName("isArchived")]
        public bool IsArchived { get; set; }

        [JsonPropertyName("events")]
        public List<PortableEventDto> Events { get; set; } = new List<PortableEventDto>();
    }

    public sealed class PortableBackupArchive
    {
        [JsonPropertyName("schemaVersion")]
        public int SchemaVersion { get; set; } = 1;

        [JsonPropertyName("exportedAtISO")]
        public string ExportedAtIso { get; set; } = string.Empty;

        [JsonPropertyName("platform")]
        public string Platform { get; set; } = "Windows";

        [JsonPropertyName("watchedVenueKeys")]
        public List<string> WatchedVenueKeys { get; set; } = new List<string>();

        [JsonPropertyName("enabledDomains")]
        public List<string> EnabledDomains { get; set; } = new List<string>();

        [JsonPropertyName("enabledRanks")]
        public List<string> EnabledRanks { get; set; } = new List<string>();

        [JsonPropertyName("reminderLeadDays")]
        public List<int> ReminderLeadDays { get; set; } = new List<int>();

        [JsonPropertyName("researchWorks")]
        public List<PortableWorkDto> ResearchWorks { get; set; } = new List<PortableWorkDto>();
    }

    public static class WorkspaceBackupAndCollisionEngine
    {
        private static readonly JsonSerializerOptions BackupJsonOptions = new JsonSerializerOptions
        {
            WriteIndented = true,
            PropertyNameCaseInsensitive = true
        };

        public static List<DeadlineCollisionAlert> DetectCollisions(
            TrackedDisplayItem item,
            IReadOnlyList<TrackedDisplayItem> candidates,
            DateTimeOffset now,
            double windowDays = 5.0)
        {
            if (item.TargetDate == null || item.TargetDate.Value <= now)
            {
                return new List<DeadlineCollisionAlert>();
            }

            var target = item.TargetDate.Value;
            var maxGapSec = windowDays * 86400.0;
            var alerts = new List<DeadlineCollisionAlert>();
            var seenWatchKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { item.WatchKey };

            foreach (var other in candidates)
            {
                if (other.Id == item.Id || other.TargetDate == null || other.TargetDate.Value <= now) continue;
                if (seenWatchKeys.Contains(other.WatchKey)) continue;

                var gapSec = (other.TargetDate.Value - target).TotalSeconds;
                if (Math.Abs(gapSec) > maxGapSec) continue;
                seenWatchKeys.Add(other.WatchKey);

                var label = other.WorkProject != null
                    ? other.WorkProject.CurrentStatusText
                    : other.MilestoneKind.Label();

                alerts.Add(new DeadlineCollisionAlert
                {
                    OtherItemId = other.Id,
                    OtherAbbr = other.Abbr,
                    OtherLabel = label,
                    OtherRank = other.Rank,
                    GapHours = gapSec / 3600.0,
                    IsPersonalWork = other.Category == TrackedCategory.PersonalRevision
                });
            }

            return alerts
                .OrderByDescending(a => a.IsPersonalWork)
                .ThenBy(a => Math.Abs(a.GapHours))
                .Take(2)
                .ToList();
        }

        public static string FormatIso8601(DateTimeOffset dt) =>
            dt.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ", CultureInfo.InvariantCulture);

        public static DateTimeOffset? ParseIso8601(string? raw)
        {
            if (string.IsNullOrWhiteSpace(raw)) return null;
            if (DateTimeOffset.TryParse(raw.Trim(), CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var dt))
            {
                return dt;
            }
            return null;
        }

        public static string ToCanonicalCamelKind(SubmissionEventKind kind)
        {
            var s = kind.ToString();
            return string.IsNullOrEmpty(s) ? "drafting" : char.ToLowerInvariant(s[0]) + s.Substring(1);
        }

        public static SubmissionEventKind ParseEventKindCaseInsensitive(string? raw)
        {
            if (!string.IsNullOrWhiteSpace(raw) &&
                Enum.TryParse<SubmissionEventKind>(raw.Trim(), ignoreCase: true, out var parsed))
            {
                return parsed;
            }
            return SubmissionEventKind.Drafting;
        }

        public static string ExportBackupJson(
            UserPreferences preferences,
            IReadOnlyList<ResearchWorkProject> researchWorks,
            DateTimeOffset? now = null)
        {
            var ts = now ?? DateTimeOffset.UtcNow;
            var archive = new PortableBackupArchive
            {
                SchemaVersion = 1,
                ExportedAtIso = FormatIso8601(ts),
                Platform = "Windows",
                WatchedVenueKeys = preferences.WatchedVenueKeys.OrderBy(k => k, StringComparer.Ordinal).ToList(),
                EnabledDomains = preferences.EnabledDomains.Select(d => d.ToString()).OrderBy(d => d, StringComparer.Ordinal).ToList(),
                EnabledRanks = preferences.EnabledRanks.Select(r => r.ToString()).OrderBy(r => r, StringComparer.Ordinal).ToList(),
                ReminderLeadDays = preferences.ReminderLeadDays.ToList(),
                ResearchWorks = researchWorks.Select(w => new PortableWorkDto
                {
                    Id = w.Id,
                    Title = w.Title,
                    CurrentVenueAbbr = w.CurrentVenueAbbr,
                    Domain = w.Domain.ToString(),
                    CurrentRank = w.CurrentRank.ToString(),
                    NextDeadlineIso = w.NextDeadline.HasValue ? FormatIso8601(w.NextDeadline.Value) : null,
                    CreatedAtIso = FormatIso8601(w.CreatedAt),
                    IsArchived = w.IsArchived,
                    Events = w.Events.Select(ev => new PortableEventDto
                    {
                        Id = ev.Id,
                        Kind = ToCanonicalCamelKind(ev.Kind),
                        TimestampIso = FormatIso8601(ev.Timestamp),
                        VenueAbbr = ev.VenueAbbr,
                        Rank = ev.Rank.ToString(),
                        ManuscriptId = ev.ManuscriptId,
                        ReviewScores = ev.ReviewScores,
                        Note = ev.Note
                    }).ToList()
                }).ToList()
            };

            return JsonSerializer.Serialize(archive, BackupJsonOptions);
        }

        public static (int ImportedWorkCount, int ImportedWatchCount) ImportBackupJson(
            string json,
            UserPreferences preferences,
            List<ResearchWorkProject> researchWorks)
        {
            var archive = JsonSerializer.Deserialize<PortableBackupArchive>(json, BackupJsonOptions);
            if (archive == null)
            {
                throw new InvalidOperationException("无效的备份文件格式");
            }

            var addedWatches = 0;
            foreach (var key in archive.WatchedVenueKeys.Where(k => !string.IsNullOrWhiteSpace(k)))
            {
                if (preferences.WatchedVenueKeys.Add(key)) addedWatches++;
            }

            var parsedDomains = archive.EnabledDomains
                .Select(d => Enum.TryParse<CCFDomain>(d, ignoreCase: true, out var dom) ? (CCFDomain?)dom : null)
                .Where(d => d.HasValue)
                .Select(d => d!.Value)
                .ToHashSet();
            if (parsedDomains.Count > 0) preferences.EnabledDomains = parsedDomains;

            var parsedRanks = archive.EnabledRanks
                .Select(r => Enum.TryParse<CCFRank>(r, ignoreCase: true, out var rk) ? (CCFRank?)rk : null)
                .Where(r => r.HasValue)
                .Select(r => r!.Value)
                .ToHashSet();
            if (parsedRanks.Count > 0) preferences.EnabledRanks = parsedRanks;

            var sanitizedLeadDays = archive.ReminderLeadDays
                .Where(d => d >= 1 && d <= 365)
                .Distinct()
                .OrderByDescending(d => d)
                .ToList();
            if (sanitizedLeadDays.Count > 0)
            {
                preferences.ReminderLeadDays = sanitizedLeadDays;
            }

            var byId = new Dictionary<string, ResearchWorkProject>(StringComparer.Ordinal);
            var orderedIds = new List<string>();
            foreach (var w in researchWorks)
            {
                if (!byId.ContainsKey(w.Id)) orderedIds.Add(w.Id);
                byId[w.Id] = w;
            }
            var importedCount = 0;

            foreach (var dto in archive.ResearchWorks)
            {
                var trimmedWorkId = (dto.Id ?? string.Empty).Trim();
                var safeWorkId = string.IsNullOrEmpty(trimmedWorkId) ? Guid.NewGuid().ToString("N") : trimmedWorkId;
                var dom = Enum.TryParse<CCFDomain>(dto.Domain, ignoreCase: true, out var pDom) ? pDom : CCFDomain.MX;
                var rk = Enum.TryParse<CCFRank>(dto.CurrentRank, ignoreCase: true, out var pRk) ? pRk : CCFRank.A;
                var created = ParseIso8601(dto.CreatedAtIso) ?? DateTimeOffset.Now;
                var nextDdl = ParseIso8601(dto.NextDeadlineIso);
                var seenEventIds = new HashSet<string>(StringComparer.Ordinal);

                var reconstructed = new ResearchWorkProject
                {
                    Id = safeWorkId,
                    Title = dto.Title,
                    CurrentVenueAbbr = dto.CurrentVenueAbbr,
                    Domain = dom,
                    CurrentRank = rk,
                    NextDeadline = nextDdl,
                    CreatedAt = created,
                    IsArchived = dto.IsArchived,
                    Events = dto.Events.Select(ev =>
                    {
                        var trimmedEvId = (ev.Id ?? string.Empty).Trim();
                        string safeEvId;
                        if (string.IsNullOrEmpty(trimmedEvId) || !seenEventIds.Add(trimmedEvId))
                        {
                            safeEvId = Guid.NewGuid().ToString("N");
                            seenEventIds.Add(safeEvId);
                        }
                        else
                        {
                            safeEvId = trimmedEvId;
                        }
                        return new SubmissionJourneyEvent
                        {
                            Id = safeEvId,
                            Kind = ParseEventKindCaseInsensitive(ev.Kind),
                            Timestamp = ParseIso8601(ev.TimestampIso) ?? created,
                            VenueAbbr = ev.VenueAbbr,
                            Rank = Enum.TryParse<CCFRank>(ev.Rank, ignoreCase: true, out var evRk) ? evRk : rk,
                            ManuscriptId = ev.ManuscriptId,
                            ReviewScores = ev.ReviewScores,
                            Note = ev.Note
                        };
                    }).ToList()
                };

                if (!byId.ContainsKey(reconstructed.Id))
                {
                    orderedIds.Insert(0, reconstructed.Id);
                }
                byId[reconstructed.Id] = reconstructed;
                importedCount++;
            }

            researchWorks.Clear();
            foreach (var id in orderedIds)
            {
                if (byId.TryGetValue(id, out var w)) researchWorks.Add(w);
            }

            return (importedCount, addedWatches);
        }
    }
}
