using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json.Serialization;

namespace PaperPulse.Core.Models
{
    [JsonConverter(typeof(JsonStringEnumConverter))]
    public enum SubmissionEventKind
    {
        Drafting,
        AbstractRegistered,
        Submitted,
        RebuttalSubmitted,
        MajorRevision,
        MinorRevision,
        RevisionSubmitted,
        Rejected,
        Withdrawn,
        Accepted,
        CameraReady
    }

    public static class SubmissionEventKindExtensions
    {
        public static readonly SubmissionEventKind[] AllKinds = new[]
        {
            SubmissionEventKind.Drafting,
            SubmissionEventKind.AbstractRegistered,
            SubmissionEventKind.Submitted,
            SubmissionEventKind.RebuttalSubmitted,
            SubmissionEventKind.MajorRevision,
            SubmissionEventKind.MinorRevision,
            SubmissionEventKind.RevisionSubmitted,
            SubmissionEventKind.Rejected,
            SubmissionEventKind.Withdrawn,
            SubmissionEventKind.Accepted,
            SubmissionEventKind.CameraReady
        };

        public static string Label(this SubmissionEventKind kind) => kind switch
        {
            SubmissionEventKind.Drafting => "立项 / 撰写准备",
            SubmissionEventKind.AbstractRegistered => "摘要占坑已锁",
            SubmissionEventKind.Submitted => "论文正式投递",
            SubmissionEventKind.RebuttalSubmitted => "Rebuttal 已交",
            SubmissionEventKind.MajorRevision => "收到大修 (Major)",
            SubmissionEventKind.MinorRevision => "收到小修 (Minor)",
            SubmissionEventKind.RevisionSubmitted => "返修稿已提交",
            SubmissionEventKind.Rejected => "未录用 / 复盘转投",
            SubmissionEventKind.Withdrawn => "主动撤稿",
            SubmissionEventKind.Accepted => "论文录用 Accepted",
            SubmissionEventKind.CameraReady => "Camera Ready 终稿",
            _ => "阶段记录"
        };

        public static string ShortStatusBadge(this SubmissionEventKind kind) => kind switch
        {
            SubmissionEventKind.Drafting => "准备投递",
            SubmissionEventKind.AbstractRegistered => "已交摘要",
            SubmissionEventKind.Submitted => "审稿中",
            SubmissionEventKind.RebuttalSubmitted => "待放榜",
            SubmissionEventKind.MajorRevision => "大修返修中",
            SubmissionEventKind.MinorRevision => "小修返修中",
            SubmissionEventKind.RevisionSubmitted => "二审中",
            SubmissionEventKind.Rejected => "待转投",
            SubmissionEventKind.Withdrawn => "已撤稿",
            SubmissionEventKind.Accepted => "已录用 🎉",
            SubmissionEventKind.CameraReady => "已完结 🎉",
            _ => "进行中"
        };

        public static bool ExpectsFollowUpDeadline(this SubmissionEventKind kind) => kind switch
        {
            SubmissionEventKind.Drafting => true,
            SubmissionEventKind.AbstractRegistered => true,
            SubmissionEventKind.MajorRevision => true,
            SubmissionEventKind.MinorRevision => true,
            SubmissionEventKind.Rejected => true,
            SubmissionEventKind.Accepted => true,
            _ => false
        };

        public static int DefaultFollowUpDays(this SubmissionEventKind kind) => kind switch
        {
            SubmissionEventKind.Drafting => 30,
            SubmissionEventKind.AbstractRegistered => 7,
            SubmissionEventKind.MajorRevision => 45,
            SubmissionEventKind.MinorRevision => 21,
            SubmissionEventKind.Rejected => 30,
            SubmissionEventKind.Accepted => 21,
            _ => 30
        };

        public static SubmissionEventKind SuggestedNextAfter(SubmissionEventKind? previous) => previous switch
        {
            null => SubmissionEventKind.Submitted,
            SubmissionEventKind.Drafting => SubmissionEventKind.Submitted,
            SubmissionEventKind.AbstractRegistered => SubmissionEventKind.Submitted,
            SubmissionEventKind.Submitted => SubmissionEventKind.RebuttalSubmitted,
            SubmissionEventKind.RebuttalSubmitted => SubmissionEventKind.Accepted,
            SubmissionEventKind.MajorRevision => SubmissionEventKind.RevisionSubmitted,
            SubmissionEventKind.MinorRevision => SubmissionEventKind.RevisionSubmitted,
            SubmissionEventKind.RevisionSubmitted => SubmissionEventKind.Accepted,
            SubmissionEventKind.Rejected => SubmissionEventKind.Submitted,
            SubmissionEventKind.Withdrawn => SubmissionEventKind.Submitted,
            SubmissionEventKind.Accepted => SubmissionEventKind.CameraReady,
            SubmissionEventKind.CameraReady => SubmissionEventKind.CameraReady,
            _ => SubmissionEventKind.Submitted
        };
    }

    public sealed class SubmissionJourneyEvent
    {
        public string Id { get; set; } = Guid.NewGuid().ToString();
        public SubmissionEventKind Kind { get; set; } = SubmissionEventKind.Drafting;
        public DateTimeOffset Timestamp { get; set; } = DateTimeOffset.UtcNow;
        public string VenueAbbr { get; set; } = string.Empty;
        public CCFRank Rank { get; set; } = CCFRank.A;
        public string? ManuscriptId { get; set; }
        public string? ReviewScores { get; set; }
        public string Note { get; set; } = string.Empty;

        public SubmissionJourneyEvent Clone() => new SubmissionJourneyEvent
        {
            Id = Id,
            Kind = Kind,
            Timestamp = Timestamp,
            VenueAbbr = VenueAbbr,
            Rank = Rank,
            ManuscriptId = ManuscriptId,
            ReviewScores = ReviewScores,
            Note = Note
        };
    }

    public sealed class ResearchWorkProject
    {
        public string Id { get; set; } = Guid.NewGuid().ToString();
        public string Title { get; set; } = string.Empty;
        public string CurrentVenueAbbr { get; set; } = string.Empty;
        public CCFDomain Domain { get; set; } = CCFDomain.MX;
        public CCFRank CurrentRank { get; set; } = CCFRank.A;
        public DateTimeOffset? NextDeadline { get; set; }
        public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
        public bool IsArchived { get; set; }
        public List<SubmissionJourneyEvent> Events { get; set; } = new List<SubmissionJourneyEvent>();

        [JsonIgnore]
        public List<SubmissionJourneyEvent> ChronologicalEvents =>
            Events.OrderBy(e => e.Timestamp).ToList();

        [JsonIgnore]
        public SubmissionJourneyEvent? LatestEvent =>
            ChronologicalEvents.LastOrDefault();

        [JsonIgnore]
        public string CurrentStatusText =>
            LatestEvent != null ? LatestEvent.Kind.ShortStatusBadge() : "准备投递";

        [JsonIgnore]
        public bool IsAccepted =>
            Events.Any(e => e.Kind == SubmissionEventKind.Accepted || e.Kind == SubmissionEventKind.CameraReady);

        [JsonIgnore]
        public List<string> VenueTrail
        {
            get
            {
                var trail = new List<string>();
                foreach (var ev in ChronologicalEvents)
                {
                    if (trail.Count == 0 || !string.Equals(trail[^1], ev.VenueAbbr, StringComparison.OrdinalIgnoreCase))
                    {
                        trail.Add(ev.VenueAbbr);
                    }
                }
                if (trail.Count == 0 && !string.IsNullOrWhiteSpace(CurrentVenueAbbr))
                {
                    trail.Add(CurrentVenueAbbr);
                }
                return trail;
            }
        }

        [JsonIgnore]
        public string VenueTrailSummary
        {
            get
            {
                var t = VenueTrail;
                return t.Count <= 1 ? CurrentVenueAbbr : string.Join(" ➔ ", t);
            }
        }

        public int ElapsedDays(DateTimeOffset now)
        {
            var start = ChronologicalEvents.FirstOrDefault()?.Timestamp ?? CreatedAt;
            var days = (int)((now - start).TotalDays) + 1;
            return Math.Max(1, days);
        }

        public ResearchWorkProject Clone() => new ResearchWorkProject
        {
            Id = Id,
            Title = Title,
            CurrentVenueAbbr = CurrentVenueAbbr,
            Domain = Domain,
            CurrentRank = CurrentRank,
            NextDeadline = NextDeadline,
            CreatedAt = CreatedAt,
            IsArchived = IsArchived,
            Events = Events.Select(e => e.Clone()).ToList()
        };
    }
}
