using System;
using System.Collections.Generic;
using System.Text.Json.Serialization;

namespace PaperPulse.Core.Models
{
    public sealed class RawRankInfo
    {
        [JsonPropertyName("ccf")]
        public string? Ccf { get; set; }

        [JsonPropertyName("core")]
        public string? Core { get; set; }

        [JsonPropertyName("thcpl")]
        public string? Thcpl { get; set; }
    }

    public sealed class RawTimelineNode
    {
        [JsonPropertyName("abstract_deadline")]
        public string? AbstractDeadline { get; set; }

        [JsonPropertyName("deadline")]
        public string? Deadline { get; set; }

        [JsonPropertyName("rebuttal_deadline")]
        public string? RebuttalDeadline { get; set; }

        [JsonPropertyName("decision_deadline")]
        public string? DecisionDeadline { get; set; }

        [JsonPropertyName("comment")]
        public string? Comment { get; set; }
    }

    public sealed class RawConferenceEdition
    {
        [JsonPropertyName("year")]
        public int Year { get; set; }

        [JsonPropertyName("id")]
        public string Id { get; set; } = string.Empty;

        [JsonPropertyName("link")]
        public string? Link { get; set; }

        [JsonPropertyName("timeline")]
        public List<RawTimelineNode>? Timeline { get; set; }

        [JsonPropertyName("timezone")]
        public string? Timezone { get; set; }

        [JsonPropertyName("date")]
        public string? Date { get; set; }

        [JsonPropertyName("place")]
        public string? Place { get; set; }
    }

    public sealed class RawConferenceVenue
    {
        [JsonPropertyName("title")]
        public string Title { get; set; } = string.Empty;

        [JsonPropertyName("description")]
        public string? Description { get; set; }

        [JsonPropertyName("sub")]
        public string Sub { get; set; } = string.Empty;

        [JsonPropertyName("rank")]
        public RawRankInfo Rank { get; set; } = new RawRankInfo();

        [JsonPropertyName("dblp")]
        public string? Dblp { get; set; }

        [JsonPropertyName("confs")]
        public List<RawConferenceEdition> Confs { get; set; } = new List<RawConferenceEdition>();

        [JsonPropertyName("conference_key")]
        public string? ConferenceKey { get; set; }

        [JsonIgnore]
        public string NormalizedAcceptanceKey
        {
            get
            {
                if (!string.IsNullOrWhiteSpace(ConferenceKey))
                {
                    return ConferenceKey.Trim().ToLowerInvariant();
                }
                var slug = string.IsNullOrWhiteSpace(Dblp) ? Title : Dblp!;
                return $"{Sub.Trim().ToLowerInvariant()}/{slug.Trim().ToLowerInvariant()}";
            }
        }
    }

    public sealed class RawAcceptanceYear
    {
        [JsonPropertyName("year")]
        public int Year { get; set; }

        [JsonPropertyName("submitted")]
        public int? Submitted { get; set; }

        [JsonPropertyName("accepted")]
        public int? Accepted { get; set; }

        [JsonPropertyName("str")]
        public string? Str { get; set; }

        [JsonPropertyName("rate")]
        public double? Rate { get; set; }

        [JsonPropertyName("source")]
        public string? Source { get; set; }
    }

    public sealed class RawAcceptanceVenue
    {
        [JsonPropertyName("title")]
        public string Title { get; set; } = string.Empty;

        [JsonPropertyName("accept_rates")]
        public List<RawAcceptanceYear> AcceptRates { get; set; } = new List<RawAcceptanceYear>();

        [JsonPropertyName("conference_key")]
        public string? ConferenceKey { get; set; }

        [JsonIgnore]
        public string NormalizedAcceptanceKey =>
            !string.IsNullOrWhiteSpace(ConferenceKey)
                ? ConferenceKey.Trim().ToLowerInvariant()
                : Title.Trim().ToLowerInvariant();
    }

    public sealed class JournalVenue
    {
        [JsonPropertyName("id")]
        public string Id { get; set; } = string.Empty;

        [JsonPropertyName("abbr")]
        public string Abbr { get; set; } = string.Empty;

        [JsonPropertyName("title")]
        public string Title { get; set; } = string.Empty;

        [JsonPropertyName("sub")]
        public string Sub { get; set; } = "MX";

        [JsonPropertyName("rank")]
        public string Rank { get; set; } = "N";

        [JsonPropertyName("publisher")]
        public string Publisher { get; set; } = string.Empty;

        [JsonPropertyName("url")]
        public string Url { get; set; } = string.Empty;

        [JsonPropertyName("cfpUrl")]
        public string? CfpUrl { get; set; }

        [JsonPropertyName("journalFirst")]
        public string? JournalFirst { get; set; }

        [JsonPropertyName("cycle")]
        public string Cycle { get; set; } = string.Empty;

        [JsonIgnore]
        public CCFDomain Domain => DomainAndRankExtensions.TryParseDomain(Sub, out var d) ? d : CCFDomain.MX;

        [JsonIgnore]
        public CCFRank CcfRank => DomainAndRankExtensions.ParseRank(Rank, CCFRank.N);
    }

    public sealed class SpecialIssueNotice
    {
        [JsonPropertyName("id")]
        public string Id { get; set; } = string.Empty;

        [JsonPropertyName("journalAbbr")]
        public string JournalAbbr { get; set; } = string.Empty;

        [JsonPropertyName("sub")]
        public string Sub { get; set; } = "MX";

        [JsonPropertyName("rank")]
        public string Rank { get; set; } = "B";

        [JsonPropertyName("kind")]
        public string Kind { get; set; } = "specialIssue";

        [JsonPropertyName("title")]
        public string Title { get; set; } = string.Empty;

        [JsonPropertyName("deadline")]
        public string Deadline { get; set; } = string.Empty;

        [JsonPropertyName("timezone")]
        public string Timezone { get; set; } = "AoE";

        [JsonPropertyName("url")]
        public string Url { get; set; } = string.Empty;

        [JsonPropertyName("isExtended")]
        public bool IsExtended { get; set; }

        [JsonPropertyName("source")]
        public string Source { get; set; } = string.Empty;

        [JsonIgnore]
        public CCFDomain Domain => DomainAndRankExtensions.TryParseDomain(Sub, out var d) ? d : CCFDomain.MX;

        [JsonIgnore]
        public CCFRank CcfRank => DomainAndRankExtensions.ParseRank(Rank, CCFRank.B);

        [JsonIgnore]
        public MilestoneKind MilestoneKind =>
            string.Equals(Kind, "journalFirst", StringComparison.OrdinalIgnoreCase)
                ? MilestoneKind.JournalFirst
                : MilestoneKind.SpecialIssue;
    }

    public sealed class FeedDiffNotice
    {
        public string Id { get; set; } = Guid.NewGuid().ToString();
        public string VenueTitle { get; set; } = string.Empty;
        public string Summary { get; set; } = string.Empty;
        public DateTimeOffset DetectedAt { get; set; } = DateTimeOffset.UtcNow;
        public string? RelatedLink { get; set; }
        public bool IsRead { get; set; }
    }

    public sealed class UserPreferences
    {
        public HashSet<CCFDomain> EnabledDomains { get; set; } = new HashSet<CCFDomain>(DomainAndRankExtensions.AllDomains);
        public HashSet<CCFRank> EnabledRanks { get; set; } = new HashSet<CCFRank>(DomainAndRankExtensions.StandardTiers);
        public HashSet<string> WatchedVenueKeys { get; set; } = new HashSet<string>();
        public WindowPinMode WindowPinMode { get; set; } = WindowPinMode.AlwaysOnTop;
        public EdgeDockSide EdgeDockSide { get; set; } = EdgeDockSide.None;
        public bool AutoHideWhenDocked { get; set; } = false;
        public bool PresentationPrivacyMode { get; set; } = false;
        public double GlassDarkness { get; set; } = 0.46;
        public List<int> ReminderLeadDays { get; set; } = new List<int> { 14, 7, 3, 1 };
        public bool NotifyAllWatchedAndRevisions { get; set; } = true;
        public bool EnableDynamicEffects { get; set; } = true;
        public bool LaunchAtLogin { get; set; } = false;
    }

    public sealed class LifecycleStagePoint
    {
        public string Id { get; init; } = string.Empty;
        public MilestoneKind Kind { get; init; }
        public string Label { get; init; } = string.Empty;
        public DateTimeOffset? Date { get; init; }
        public bool IsCompleted { get; init; }
        public bool IsCurrent { get; init; }
    }

    public sealed class AcceptanceYearPoint
    {
        public int Year { get; init; }
        public int Submitted { get; init; }
        public int Accepted { get; init; }
        public double Rate { get; init; } // 0.0 .. 1.0

        public string RatePercentText => $"{Rate * 100.0:F1}%";
    }

    public enum TrackedCategory
    {
        ConferenceSubmission,
        NotificationAndRebuttal,
        SpecialIssueAndJF,
        CoreJournal,
        PersonalRevision
    }

    public sealed class TrackedDisplayItem
    {
        public string Id { get; init; } = string.Empty;
        public string WatchKey { get; init; } = string.Empty;
        public TrackedCategory Category { get; init; }
        public string Abbr { get; init; } = string.Empty;
        public string FullName { get; init; } = string.Empty;
        public string? YearLabel { get; init; }
        public CCFDomain Domain { get; init; }
        public CCFRank Rank { get; init; }
        public string? CoreRank { get; init; }
        public string? ThcplRank { get; init; }
        public MilestoneKind MilestoneKind { get; init; }
        public string? RoundComment { get; init; }
        public DateTimeOffset? TargetDate { get; init; }
        public string? RawTimezone { get; init; }
        public string? Place { get; init; }
        public string? DateRangeText { get; init; }
        public string Link { get; init; } = "https://ccfddl.com/";
        public string? CfpLink { get; init; }
        public string? Publisher { get; init; }
        public string? JournalFirstNote { get; init; }
        public string? CycleNote { get; init; }
        public bool IsExtended { get; init; }
        public List<LifecycleStagePoint> Stages { get; init; } = new List<LifecycleStagePoint>();
        public List<AcceptanceYearPoint> AcceptanceHistory { get; init; } = new List<AcceptanceYearPoint>();
        public List<SpecialIssueNotice> OpenSpecialIssues { get; init; } = new List<SpecialIssueNotice>();
        public ResearchWorkProject? WorkProject { get; init; }
    }
}
