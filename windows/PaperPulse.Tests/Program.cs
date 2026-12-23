using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using PaperPulse.Core.Models;
using PaperPulse.Core.Services;

namespace PaperPulse.Tests
{
    public static class Program
    {
        private static int _passed;
        private static readonly List<string> Failures = new List<string>();

        private static void Expect(bool condition, string message)
        {
            if (condition)
            {
                _passed++;
            }
            else
            {
                Failures.Add(message);
                Console.Error.WriteLine($"  [FAIL] {message}");
            }
        }

        public static int Main()
        {
            Console.WriteLine("=== PaperPulse for Windows Automated Core Test Suite ===");

            TestTimeEngineAndDst();
            TestDomainOrderAndBundledSeeds();
            TestConferenceMultiRoundAndCollisionFreeAcceptance();
            TestEmseHtmlSlugParserAndFeedDiffNeutrality();
            TestRfc5545IcsFoldingAndUidDedup();
            TestQuickCommandRelayLockAndPdfInspector();
            TestStoreNeutralityAndPaperJourneyLifecycle();

            if (Failures.Count > 0)
            {
                Console.Error.WriteLine($"\nFAILED: {Failures.Count} test(s) failed, {_passed} passed.");
                return 1;
            }

            Console.WriteLine($"\nALL TESTS PASSED [{_passed}/{_passed}] — PaperPulse.Core verified 100% green.");
            return 0;
        }

        private static void TestTimeEngineAndDst()
        {
            // 1. AoE (UTC-12) -> Beijing UTC+8 (+20h rollover)
            var aoe = DeadlineTimeEngine.ParseDeadlineDate("2026-08-01 23:59:59", "AoE");
            Expect(aoe != null, "AoE deadline should parse");
            var bjTz = TimeZoneInfo.CreateCustomTimeZone("BJ", TimeSpan.FromHours(8), "Beijing", "BJ");
            Expect(DeadlineTimeEngine.FormatLocalDeadline(aoe!.Value, bjTz) == "2026-08-02 19:59",
                "AoE 2026-08-01 23:59:59 must convert to 2026-08-02 19:59 UTC+8");

            // 2. PT winter (PST UTC-8) vs summer (PDT UTC-7)
            var ptWinter = DeadlineTimeEngine.ParseDeadlineDate("2026-01-15 23:59:59", "PT");
            var ptSummer = DeadlineTimeEngine.ParseDeadlineDate("2026-07-15 23:59:59", "PT");
            Expect(ptWinter != null && ptWinter.Value.Offset == TimeSpan.FromHours(-8),
                $"Winter PT must be UTC-8 (PST), got {ptWinter?.Offset}");
            Expect(ptSummer != null && ptSummer.Value.Offset == TimeSpan.FromHours(-7),
                $"Summer PT must be UTC-7 (PDT), got {ptSummer?.Offset}");

            // 3. Compact 4-digit offset UTC+0800 & invalid UTC+99 fallback
            var compact8 = DeadlineTimeEngine.ParseDeadlineDate("2026-09-10 18:00:00", "UTC+0800");
            Expect(compact8 != null && compact8.Value.Offset == TimeSpan.FromHours(8),
                "UTC+0800 must parse to +08:00");
            var invalid99 = DeadlineTimeEngine.ParseTimeZone("UTC+99");
            Expect(invalid99.BaseUtcOffset == TimeSpan.FromHours(-12),
                "Out-of-range UTC+99 must safely fall back to AoE (-12:00)");

            // 4. Dynamic timezone label
            var nycTz = TimeZoneInfo.CreateCustomTimeZone("NYC", TimeSpan.FromHours(-5), "NYC", "NYC");
            Expect(DeadlineTimeEngine.LocalTimeZoneLabel(aoe.Value, bjTz) == "北京时间",
                "UTC+8 must display '北京时间'");
            Expect(DeadlineTimeEngine.LocalTimeZoneLabel(aoe.Value, nycTz).Contains("UTC-5"),
                "Non-UTC+8 timezone must display dynamic local offset label");
        }

        private static void TestDomainOrderAndBundledSeeds()
        {
            // 5. Official CCF 1-10 order: DS, NW, SC, SE, DB, CT, CG, AI, HI, MX
            var expectedOrder = new[]
            {
                CCFDomain.DS, CCFDomain.NW, CCFDomain.SC, CCFDomain.SE, CCFDomain.DB,
                CCFDomain.CT, CCFDomain.CG, CCFDomain.AI, CCFDomain.HI, CCFDomain.MX
            };
            Expect(DomainAndRankExtensions.AllDomains.SequenceEqual(expectedOrder),
                "CCFDomain.AllDomains must strictly follow CCF official 1-10 directory order (DS..MX)");

            var tmpDir = Path.Combine(Path.GetTempPath(), $"PPTests-{Guid.NewGuid():N}");
            try
            {
                var svc = new PaperPulseDataService(tmpDir);
                var snap = svc.LoadInitialSnapshot();

                // 6. Bundled manifest resources verification
                Expect(snap.Conferences.Count >= 380, $"Expected >= 380 bundled CCF conferences, got {snap.Conferences.Count}");
                Expect(snap.Journals.Count >= 145, $"Expected >= 145 bundled CCF journals across 10 domains, got {snap.Journals.Count}");
                Expect(snap.SpecialIssues.Count >= 20, $"Expected >= 20 bundled cross-domain special issues, got {snap.SpecialIssues.Count}");

                // Every one of the 10 CCF domains must have bundled journals AND special issues
                foreach (var dom in DomainAndRankExtensions.AllDomains)
                {
                    Expect(snap.Journals.Any(j => j.Domain == dom), $"Missing bundled journals for domain {dom}");
                    Expect(snap.SpecialIssues.Any(s => s.Domain == dom), $"Missing bundled special issues for domain {dom}");
                }

                // 7. SC/fse vs SE/fse conference_key collision-free disambiguation
                Expect(snap.AcceptanceMap.ContainsKey("SC/fse") && snap.AcceptanceMap.ContainsKey("SE/fse"),
                    "AcceptanceMap must disambiguate SC/fse (Fast Software Encryption) and SE/fse (Foundations of Software Engineering)");
                Expect(!snap.AcceptanceMap.ContainsKey("FSE"),
                    "Ambiguous bare title 'FSE' must NOT pollute AcceptanceMap");
            }
            finally
            {
                try { Directory.Delete(tmpDir, recursive: true); } catch { }
            }
        }

        private static void TestConferenceMultiRoundAndCollisionFreeAcceptance()
        {
            var now = new DateTimeOffset(2026, 4, 15, 0, 0, 0, TimeSpan.Zero);

            // Multi-cycle conference (Cycle 1 passed submission & awaiting notification; Cycle 2 & Cycle 3 upcoming) + TBD venue
            var venues = new List<RawConferenceVenue>
            {
                new RawConferenceVenue
                {
                    Title = "CCS",
                    Description = "ACM Conference on Computer and Communications Security",
                    Sub = "SC",
                    ConferenceKey = "SC/ccs",
                    Rank = new RawRankInfo { Ccf = "A" },
                    Confs = new List<RawConferenceEdition>
                    {
                        new RawConferenceEdition
                        {
                            Year = 2026,
                            Id = "ccs26",
                            Link = "https://www.sigsac.org/ccs/CCS2026/",
                            Timezone = "AoE",
                            Timeline = new List<RawTimelineNode>
                            {
                                new RawTimelineNode
                                {
                                    Comment = "First Cycle",
                                    Deadline = "2026-01-14 23:59:59",
                                    DecisionDeadline = "2026-05-01 23:59:59"
                                },
                                new RawTimelineNode
                                {
                                    Comment = "Second Cycle",
                                    AbstractDeadline = "2026-04-22 23:59:59",
                                    Deadline = "2026-04-29 23:59:59",
                                    DecisionDeadline = "2026-07-18 23:59:59"
                                }
                            }
                        }
                    }
                },
                new RawConferenceVenue
                {
                    Title = "CVPR",
                    Description = "IEEE/CVF Conference on Computer Vision and Pattern Recognition",
                    Sub = "AI",
                    ConferenceKey = "AI/cvpr",
                    Rank = new RawRankInfo { Ccf = "A" },
                    Confs = new List<RawConferenceEdition>
                    {
                        new RawConferenceEdition
                        {
                            Year = 2026,
                            Id = "cvpr26",
                            Timezone = "PT",
                            Timeline = new List<RawTimelineNode>
                            {
                                new RawTimelineNode
                                {
                                    Deadline = "TBD",
                                    DecisionDeadline = "2026-06-20 23:59:59"
                                }
                            }
                        }
                    }
                }
            };

            var (subs, notifs) = DeadlineTimeEngine.ResolveConferenceItems(
                venues,
                new Dictionary<string, List<AcceptanceYearPoint>>(),
                now);

            Expect(subs.Count == 1 && subs[0].Abbr == "CCS" && subs[0].RoundComment == "Second Cycle",
                "CCS Second Cycle upcoming submission must be resolved");
            Expect(notifs.Count == 1 && notifs[0].Abbr == "CCS" && notifs[0].RoundComment == "First Cycle",
                "CCS First Cycle upcoming decision notification must be resolved simultaneously");
            Expect(notifs.All(n => n.Abbr != "CVPR"),
                "TBD submission deadline must NOT leak premature decision notification");
        }

        private static void TestEmseHtmlSlugParserAndFeedDiffNeutrality()
        {
            const string sampleHtml = @"
<h2 id=""open-calls-for-papers"">Open Calls for Papers</h2>
<ul>
  <li><a href=""/special_issues/2026_AI4SE.html"">AI for Software Reliability</a> (<del>March 1, 2026</del> submit by October 15, 2026)</li>
</ul>";

            var parsed = PaperPulseDataService.ParseEmseSpecialIssuesHtml(sampleHtml);
            Expect(parsed.Count == 1, "EMSE HTML parser should extract open CFP entry");
            Expect(parsed[0].Id == "si-emse-2026-ai4se" && parsed[0].IsExtended,
                $"EMSE deterministic slug & IsExtended expected, got {parsed[0].Id} / {parsed[0].IsExtended}");

            // Neutral Feed Diff: only AI enabled -> AI CCF-A update triggers notice, SE CCF-A update does NOT
            var oldConfs = new List<RawConferenceVenue>
            {
                new RawConferenceVenue
                {
                    Title = "NeurIPS", Sub = "AI", Rank = new RawRankInfo { Ccf = "A" },
                    Confs = new List<RawConferenceEdition> { new RawConferenceEdition { Year = 2025, Timeline = new List<RawTimelineNode>() } }
                },
                new RawConferenceVenue
                {
                    Title = "ICSE", Sub = "SE", Rank = new RawRankInfo { Ccf = "A" },
                    Confs = new List<RawConferenceEdition> { new RawConferenceEdition { Year = 2025, Timeline = new List<RawTimelineNode>() } }
                }
            };
            var newConfs = new List<RawConferenceVenue>
            {
                new RawConferenceVenue
                {
                    Title = "NeurIPS", Sub = "AI", Rank = new RawRankInfo { Ccf = "A" },
                    Confs = new List<RawConferenceEdition> { new RawConferenceEdition { Year = 2026, Timeline = new List<RawTimelineNode>() } }
                },
                new RawConferenceVenue
                {
                    Title = "ICSE", Sub = "SE", Rank = new RawRankInfo { Ccf = "A" },
                    Confs = new List<RawConferenceEdition> { new RawConferenceEdition { Year = 2026, Timeline = new List<RawTimelineNode>() } }
                }
            };

            var diffs = PaperPulseDataService.DetectFeedChanges(
                oldConfs,
                newConfs,
                Array.Empty<SpecialIssueNotice>(),
                Array.Empty<SpecialIssueNotice>(),
                new HashSet<string>(),
                new HashSet<CCFDomain> { CCFDomain.AI });

            Expect(diffs.Count == 1 && diffs[0].VenueTitle.StartsWith("NeurIPS"),
                "Feed diff detection must strictly respect user's enabled domains with zero SE bias");
        }

        private static void TestRfc5545IcsFoldingAndUidDedup()
        {
            var item = new TrackedDisplayItem
            {
                Id = "conf-sub-AI-neurips26-0",
                WatchKey = "conf:AI:NeurIPS",
                Category = TrackedCategory.ConferenceSubmission,
                Abbr = "NeurIPS",
                FullName = "Annual Conference on Neural Information Processing Systems 超长中文学术会议描述用于验证UTF8字节折行边界安全性",
                YearLabel = "2026",
                Domain = CCFDomain.AI,
                Rank = CCFRank.A,
                MilestoneKind = MilestoneKind.PaperDeadline,
                TargetDate = new DateTimeOffset(2026, 5, 22, 12, 0, 0, TimeSpan.Zero),
                Link = "https://neurips.cc/"
            };

            // Pass duplicate items to verify UID deduplication
            var ics = CalendarExportService.GenerateIcs(new[] { item, item });
            var lines = ics.Split("\r\n", StringSplitOptions.RemoveEmptyEntries);
            Expect(lines.All(line => Encoding.UTF8.GetByteCount(line) <= 75),
                "Every RFC 5545 .ics line must be <= 75 UTF-8 octets");
            var veventCount = lines.Count(l => l == "BEGIN:VEVENT");
            Expect(veventCount == 1, $"Duplicate items must be deduplicated by VEVENT UID, got {veventCount}");
        }

        private static void TestQuickCommandRelayLockAndPdfInspector()
        {
            var catalog = new List<VenueCatalogEntry>
            {
                new VenueCatalogEntry { Abbr = "ISSTA", Domain = CCFDomain.SE, Rank = CCFRank.A },
                new VenueCatalogEntry { Abbr = "IS", Domain = CCFDomain.DB, Rank = CCFRank.B },
                new VenueCatalogEntry { Abbr = "CSCW (JCSCW)", Domain = CCFDomain.HI, Rank = CCFRank.B },
                new VenueCatalogEntry { Abbr = "TPAMI", Domain = CCFDomain.AI, Rank = CCFRank.A }
            };
            var now = new DateTimeOffset(2026, 6, 1, 10, 0, 0, TimeSpan.FromHours(8));

            // Exact match "+ is" must resolve to "IS" (DB/B), NOT hijacked by prefix "ISSTA" (SE/A)!
            var cmdIs = QuickCommandParser.Parse("+ is r1 30d", catalog, now);
            Expect(cmdIs != null && cmdIs.VenueAbbr == "IS" && cmdIs.Domain == CCFDomain.DB,
                $"`+ is` must exact-match IS (DB), got {cmdIs?.VenueAbbr}");

            // Parenthesized alias "+ jcscw" must match "CSCW (JCSCW)"
            var cmdAlias = QuickCommandParser.Parse("+ jcscw r2 21d", catalog, now);
            Expect(cmdAlias != null && cmdAlias.VenueAbbr == "CSCW (JCSCW)" && cmdAlias.EventKind == SubmissionEventKind.MinorRevision,
                "`+ jcscw` must match parenthesized alias CSCW (JCSCW)");

            // Hard Abstract Lock 96h warning
            var lockItem = new TrackedDisplayItem
            {
                Id = "lock-1",
                WatchKey = "conf:AI:AAAI",
                Category = TrackedCategory.ConferenceSubmission,
                Abbr = "AAAI",
                FullName = "AAAI",
                Domain = CCFDomain.AI,
                Rank = CCFRank.A,
                MilestoneKind = MilestoneKind.AbstractDeadline,
                TargetDate = now.AddHours(48),
                Stages = new List<LifecycleStagePoint>
                {
                    new LifecycleStagePoint { Id = "abs", Kind = MilestoneKind.AbstractDeadline, Label = "摘要", Date = now.AddHours(48), IsCurrent = true },
                    new LifecycleStagePoint { Id = "paper", Kind = MilestoneKind.PaperDeadline, Label = "全文", Date = now.AddDays(9) }
                }
            };
            Expect(DeadlineTimeEngine.HasHardAbstractLockWarning(lockItem, now),
                "Abstract deadline within 96h before distinct paper deadline must trigger Hard Abstract Lock");

            // LocalPdfPageInspector test on synthetic 12-page PDF
            var tmpPdf = Path.Combine(Path.GetTempPath(), $"paper-{Guid.NewGuid():N}.pdf");
            try
            {
                File.WriteAllText(tmpPdf, "%PDF-1.7\n1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n2 0 obj << /Type /Pages /Count 12 /Kids [] >> endobj\n%%EOF", Encoding.ASCII);
                var status = LocalPdfPageInspector.Inspect(tmpPdf, pageLimit: 10);
                Expect(status != null && status.CurrentPageCount == 12 && status.IsOverLimit,
                    "LocalPdfPageInspector must detect 12/10 over-limit PDF accurately");
            }
            finally
            {
                try { File.Delete(tmpPdf); } catch { }
            }
        }

        private static void TestStoreNeutralityAndPaperJourneyLifecycle()
        {
            var tmpDir = Path.Combine(Path.GetTempPath(), $"PPStore-{Guid.NewGuid():N}");
            try
            {
                var svc = new PaperPulseDataService(tmpDir);
                var store = new PaperPulseStore(svc);

                // 1. Fresh user defaults: ALL 10 domains enabled, zero pre-watched venues, strictly chronological conference sorting
                Expect(store.Preferences.EnabledDomains.Count == 10, "Fresh install must enable all 10 CCF domains");
                Expect(store.Preferences.WatchedVenueKeys.Count == 0, "Fresh install must have zero domain-biased watched venues");
                for (var i = 1; i < store.ConferenceItems.Count; i++)
                {
                    var prev = store.ConferenceItems[i - 1].TargetDate ?? DateTimeOffset.MaxValue;
                    var curr = store.ConferenceItems[i].TargetDate ?? DateTimeOffset.MaxValue;
                    if (curr < prev)
                    {
                        Expect(false, $"ConferenceItems must be strictly chronological with zero SE sorting boost (index {i})");
                        break;
                    }
                }
                _passed++;

                // 2. Multi-stage ResearchWorkProject journey: NeurIPS -> Reject -> TPAMI -> Major Revision -> Accepted -> Archive & Restore
                var t0 = DateTimeOffset.Now.AddDays(-60);
                var work = store.CreateResearchWork(
                    "SparseMoE: 动态路由专家推理加速",
                    "NeurIPS",
                    CCFDomain.AI,
                    CCFRank.A,
                    SubmissionEventKind.Submitted,
                    t0,
                    "#2048",
                    null,
                    "首投 NeurIPS 主会",
                    null);

                store.AppendJourneyEvent(work.Id, SubmissionEventKind.Rejected, t0.AddDays(40), "NeurIPS", CCFDomain.AI, CCFRank.A, "#2048", "5/4/4", "转投期刊扩展实验", null);
                store.AppendJourneyEvent(work.Id, SubmissionEventKind.MajorRevision, t0.AddDays(50), "TPAMI", CCFDomain.AI, CCFRank.A, "TPAMI-26-99", "Major", "收到一审大修", DateTimeOffset.Now.AddDays(30));
                store.AppendJourneyEvent(work.Id, SubmissionEventKind.Accepted, DateTimeOffset.Now, "TPAMI", CCFDomain.AI, CCFRank.A, "TPAMI-26-99", "Accept", "二审正式录用", null);

                var refreshed = store.ResearchWorks.First(w => w.Id == work.Id);
                Expect(refreshed.VenueTrailSummary == "NeurIPS ➔ TPAMI", $"Expected 'NeurIPS ➔ TPAMI', got '{refreshed.VenueTrailSummary}'");
                Expect(refreshed.IsAccepted && refreshed.Events.Count == 4, "Work should be marked Accepted with 4 journey milestones");

                // Archive & Restore round-trip
                store.ToggleWorkArchived(work.Id);
                Expect(store.PersonalRevisionItems.Count == 0 && store.ArchivedWorkItems.Count == 1,
                    "Archived work must move cleanly from PersonalRevisionItems to ArchivedWorkItems");

                store.ToggleWorkArchived(work.Id);
                Expect(store.PersonalRevisionItems.Count == 1 && store.ArchivedWorkItems.Count == 0,
                    "Restored work must return cleanly to PersonalRevisionItems");

                // 3. Cross-Platform Motion Physics, ECG Oscilloscope Curve & Celebration Confetti Verification
                Expect(store.CelebrationBurstToken >= 1,
                    "Recording Accepted milestone must automatically increment CelebrationBurstToken");

                var rPeak = MotionEffectsMath.EcgNormalizedY(0.43);
                var baseline = Math.Abs(MotionEffectsMath.EcgNormalizedY(0.02));
                Expect(rPeak < -0.90 && baseline < 0.02,
                    $"ECG waveform must produce sharp R-wave spike ({rPeak:F2}) over calm baseline");

                var headGlow = MotionEffectsMath.EcgPhosphorIntensity(0.49, 0.50);
                var farTrail = MotionEffectsMath.EcgPhosphorIntensity(0.90, 0.50);
                Expect(headGlow > 0.90 && farTrail == 0.0,
                    "ECG phosphor trail must decay behind head with zero wrap-ahead leakage");

                var seeds = MotionEffectsMath.GenerateCelebrationSeeds(38, 3);
                var hasMid = MotionEffectsMath.TryEvaluateParticle(seeds[0], 0.35, 700, 700, out var midFrame);
                var hasExpired = MotionEffectsMath.TryEvaluateParticle(seeds[0], 1.60, 700, 700, out _);
                Expect(seeds.Count == 38 && hasMid && midFrame.Opacity > 0.7 && !hasExpired,
                    "Celebration foil confetti must generate 38 deterministic 3D particles and self-terminate cleanly");

                // 4. Academic Pulse Calendar Engine (AoE -> UTC+8 Day Bucketing, Watched 4-Stage Dedup, Personal Submission History & Scope Filtering)
                var tzUtc8 = TimeZoneInfo.CreateCustomTimeZone("UTC+8", TimeSpan.FromHours(8), "UTC+8", "UTC+8");
                var aoeDeadline = DeadlineTimeEngine.ParseDeadlineDate("2026-08-01 23:59:59", "AoE")!.Value;
                var localDay = CalendarDayKey.FromDate(aoeDeadline, tzUtc8);
                Expect(localDay == new CalendarDayKey(2026, 8, 2),
                    $"AoE deadline 2026-08-01 23:59:59 must bucket into UTC+8 day 2026-08-02, got {localDay.Year}-{localDay.Month}-{localDay.Day}");

                var prevDec = AcademicCalendarEngine.StepMonth(2026, 1, -1);
                var nextJan = AcademicCalendarEngine.StepMonth(2026, 12, 1);
                Expect(prevDec.Year == 2025 && prevDec.Month == 12 && nextJan.Year == 2027 && nextJan.Month == 1,
                    "AcademicCalendarEngine.StepMonth must roll cleanly across Dec <-> Jan year boundaries");

                var calNow = new DateTimeOffset(2026, 8, 10, 12, 0, 0, TimeSpan.FromHours(8));
                var dAbs = new DateTimeOffset(2026, 8, 4, 23, 59, 59, TimeSpan.FromHours(8));
                var dPap = new DateTimeOffset(2026, 8, 11, 23, 59, 59, TimeSpan.FromHours(8));
                var dReb = new DateTimeOffset(2026, 8, 20, 23, 59, 59, TimeSpan.FromHours(8));
                var dDec = new DateTimeOffset(2026, 8, 28, 23, 59, 59, TimeSpan.FromHours(8));
                var watchedConf = new TrackedDisplayItem
                {
                    Id = "conf-sub-DS-osdi26",
                    WatchKey = "conf:DS:OSDI",
                    Category = TrackedCategory.ConferenceSubmission,
                    Abbr = "OSDI",
                    FullName = "USENIX Symposium on Operating Systems Design and Implementation",
                    YearLabel = "2026",
                    Domain = CCFDomain.DS,
                    Rank = CCFRank.A,
                    MilestoneKind = MilestoneKind.PaperDeadline,
                    TargetDate = dPap,
                    Stages = new List<LifecycleStagePoint>
                    {
                        new LifecycleStagePoint { Id = "s1", Kind = MilestoneKind.AbstractDeadline, Label = "摘要", Date = dAbs, IsCompleted = true },
                        new LifecycleStagePoint { Id = "s2", Kind = MilestoneKind.PaperDeadline, Label = "全文", Date = dPap, IsCurrent = true },
                        new LifecycleStagePoint { Id = "s3", Kind = MilestoneKind.RebuttalDeadline, Label = "Rebuttal", Date = dReb },
                        new LifecycleStagePoint { Id = "s4", Kind = MilestoneKind.DecisionNotification, Label = "放榜", Date = dDec }
                    }
                };
                var calWork = new ResearchWorkProject
                {
                    Id = "w-cal-1",
                    Title = "CXL-KVCache",
                    CurrentVenueAbbr = "TPAMI",
                    Domain = CCFDomain.AI,
                    CurrentRank = CCFRank.A,
                    NextDeadline = new DateTimeOffset(2026, 8, 25, 23, 59, 59, TimeSpan.FromHours(8)),
                    CreatedAt = dAbs,
                    Events = new List<SubmissionJourneyEvent>
                    {
                        new SubmissionJourneyEvent { Kind = SubmissionEventKind.Submitted, Timestamp = dAbs, VenueAbbr = "NeurIPS", Rank = CCFRank.A, Note = "初投" },
                        new SubmissionJourneyEvent { Kind = SubmissionEventKind.Accepted, Timestamp = new DateTimeOffset(2026, 8, 18, 10, 0, 0, TimeSpan.FromHours(8)), VenueAbbr = "TPAMI", Rank = CCFRank.A, Note = "录用" }
                    }
                };
                var watchedSet = new HashSet<string> { "conf:DS:OSDI" };
                var snapAll = AcademicCalendarEngine.BuildSnapshot(
                    2026, 8, new CalendarDayKey(2026, 8, 18), CalendarScopeFilter.All,
                    watchedSet, new[] { watchedConf }, new[] { watchedConf }, Array.Empty<TrackedDisplayItem>(),
                    Array.Empty<TrackedDisplayItem>(), new[] { calWork }, calNow, tzUtc8);

                Expect(snapAll.Cells.Count == 42 && snapAll.WatchedMonthCount == 4 && snapAll.PersonalMonthCount == 3,
                    $"CalendarViewSnapshot must build 42-cell grid with 4 watched + 3 personal nodes, got {snapAll.Cells.Count}/{snapAll.WatchedMonthCount}/{snapAll.PersonalMonthCount}");

                var aug18Cell = snapAll.Cells.FirstOrDefault(c => c.DayKey == new CalendarDayKey(2026, 8, 18));
                Expect(aug18Cell != null && aug18Cell.HasAcceptedCelebration && snapAll.SelectedDayEntries.Count == 1,
                    "Accepted paper milestone must set HasAcceptedCelebration on 2026-08-18 cell");

                var snapWatchedOnly = AcademicCalendarEngine.BuildSnapshot(
                    2026, 8, new CalendarDayKey(2026, 8, 11), CalendarScopeFilter.WatchedVenues,
                    watchedSet, new[] { watchedConf }, Array.Empty<TrackedDisplayItem>(), Array.Empty<TrackedDisplayItem>(),
                    Array.Empty<TrackedDisplayItem>(), new[] { calWork }, calNow, tzUtc8);
                var snapPersonalOnly = AcademicCalendarEngine.BuildSnapshot(
                    2026, 8, new CalendarDayKey(2026, 8, 18), CalendarScopeFilter.PersonalSubmissions,
                    watchedSet, new[] { watchedConf }, Array.Empty<TrackedDisplayItem>(), Array.Empty<TrackedDisplayItem>(),
                    Array.Empty<TrackedDisplayItem>(), new[] { calWork }, calNow, tzUtc8);

                Expect(snapWatchedOnly.WatchedMonthCount == 4 && snapWatchedOnly.PersonalMonthCount == 0 &&
                       snapPersonalOnly.WatchedMonthCount == 0 && snapPersonalOnly.PersonalMonthCount == 3,
                    "Calendar scope filter must cleanly isolate Watched Conferences (4) vs Personal Submissions (3)");

                // 5. Multi-Monitor Tray/Hotkey Summon, 58px Rail Seam Ownership, Desktop-Pin Elevation & Unplug Self-Healing
                var monA = new MonitorBoundsSnapshot
                {
                    Id = "mon-laptop",
                    IsPrimary = true,
                    FullFrame = new ScreenRect2D(0, 0, 1920, 1080),
                    WorkArea = new ScreenRect2D(0, 0, 1920, 1032)
                };
                var monB = new MonitorBoundsSnapshot
                {
                    Id = "mon-ext4k",
                    IsPrimary = false,
                    FullFrame = new ScreenRect2D(1920, 0, 2560, 1440),
                    WorkArea = new ScreenRect2D(1920, 0, 2560, 1392)
                };
                var monUpper = new MonitorBoundsSnapshot
                {
                    Id = "mon-upper",
                    IsPrimary = false,
                    FullFrame = new ScreenRect2D(0, -1080, 1920, 1080),
                    WorkArea = new ScreenRect2D(0, -1080, 1920, 1032)
                };
                var multiScreens = new[] { monA, monB, monUpper };

                var trayEdgeClickB = MultiMonitorPlacementEngine.ResolveScreenForPoint(3200, 1440, multiScreens);
                var upperTraySeamClick = MultiMonitorPlacementEngine.ResolveScreenForPoint(800, 0, multiScreens);
                Expect(trayEdgeClickB?.Id == "mon-ext4k" && upperTraySeamClick?.Id == "mon-upper",
                    "Bottom-edge Fitts tray click & vertical monitor seam click must resolve to exact clicked monitor");

                // 58px collapsed rail at x=[1930, 1988] on monB while 700px outer transparent canvas center (1304+350=1654) is still on monA
                var railOnSeam = MultiMonitorPlacementEngine.VisibleMainIslandRectWpf(
                    1304, 120, 700, 700, 16, 16, 58, 562, flipDetailToLeft: true, isEdgeTucked: false);
                var railScreen = MultiMonitorPlacementEngine.ResolveScreenForVisibleIsland(railOnSeam, multiScreens);
                Expect(Math.Abs(railOnSeam.Left - 1930) < 0.1 && railScreen?.Id == "mon-ext4k",
                    "58px collapsed rail inside 700px transparent canvas must resolve to mon-ext4k by visible island rather than outer canvas center");

                // Clicking Tray/Hotkey while cursor is on Monitor B and panel is visible on Monitor A must summon & relocate to Monitor B (NOT hide!)
                var islandOnA = new ScreenRect2D(20, 80, 332, 656);
                var crossDec = MultiMonitorPlacementEngine.DecideSummonOrHide(
                    isWindowVisible: true,
                    isEdgeTucked: false,
                    pinMode: WindowPinMode.AlwaysOnTop,
                    isTemporarilyRaisedAboveWindows: false,
                    currentIslandRect: islandOnA,
                    targetScreen: monB);
                Expect(!crossDec.ShouldHide && crossDec.ShouldRelocate && crossDec.TargetScreenId == "mon-ext4k",
                    "Tray/Hotkey summon on Display B while panel is on Display A must relocate to Display B instead of hiding");

                var relocatedB = MultiMonitorPlacementEngine.ComputeSafeWindowOriginWpf(
                    4, 64, monA, monB, 700, 700, 16, 16, 4, 332, 656,
                    hasOpenDetailCard: false, detailCardTotalSpan: 328, EdgeDockSide.Right, currentFlipDetailToLeft: false);
                var islandAfterRelocB = MultiMonitorPlacementEngine.VisibleMainIslandRectWpf(
                    relocatedB.Left, relocatedB.Top, 700, 700, 16, 16, 332, 656, relocatedB.FlipDetailToLeft, isEdgeTucked: false);
                var secondClickB = MultiMonitorPlacementEngine.DecideSummonOrHide(
                    isWindowVisible: true,
                    isEdgeTucked: false,
                    pinMode: WindowPinMode.AlwaysOnTop,
                    isTemporarilyRaisedAboveWindows: false,
                    currentIslandRect: islandAfterRelocB,
                    targetScreen: monB);
                Expect(MultiMonitorPlacementEngine.IsIslandClearlyVisible(islandAfterRelocB, monB, 0.99) && secondClickB.ShouldHide,
                    "Relocated island must fit 100% inside Display B WorkArea and hide cleanly on second same-screen click");

                // DesktopPinned buried window elevates on first summon, hides on second summon
                var pinFirst = MultiMonitorPlacementEngine.DecideSummonOrHide(
                    true, false, WindowPinMode.DesktopPinned, isTemporarilyRaisedAboveWindows: false, islandAfterRelocB, monB);
                var pinSecond = MultiMonitorPlacementEngine.DecideSummonOrHide(
                    true, false, WindowPinMode.DesktopPinned, isTemporarilyRaisedAboveWindows: true, islandAfterRelocB, monB);
                Expect(!pinFirst.ShouldHide && pinFirst.ShouldRaiseAboveWindows && pinSecond.ShouldHide,
                    "DesktopPinned buried window must raise above covering windows on first summon instead of hiding");

                // Multi-monitor internal seam protection: cursor deep on Monitor B must never falsely untuck handle on Monitor A's right seam
                var seamNoise = MultiMonitorPlacementEngine.EvaluateTuckedEdgeCursorZone(
                    2450, 360, monA.WorkArea, EdgeDockSide.Right, flipDetailToLeft: true, handleTop: 300, handleBottom: 432);
                var seamHit = MultiMonitorPlacementEngine.EvaluateTuckedEdgeCursorZone(
                    1916, 360, monA.WorkArea, EdgeDockSide.Right, flipDetailToLeft: true, handleTop: 300, handleBottom: 432);
                Expect(!seamNoise.ShouldAnticipate && !seamNoise.ShouldUntuck && seamHit.ShouldAnticipate && seamHit.ShouldUntuck,
                    "Multi-monitor internal seam bounds must prevent adjacent-monitor cursor movement from falsely untucking edge handle");

                // 6. V2.5 4-Role Audit Enhancements: Bezier Laser Curve Lock, +-5d Collision Radar, Portable Cross-Platform Backup, Instant Undo, Metadata Edit & Keyboard Nav
                var bezQuarter = MotionEffectsMath.HorizontalTangentBezierPoint(0, 80, 100, 20, 0.25);
                var bezHalf = MotionEffectsMath.SparklineBezierPoint(new[] { (0.0, 80.0), (100.0, 20.0) }, 0.50);
                Expect(Math.Abs(bezQuarter.Y - 70.625) < 0.01 && Math.Abs(bezHalf.X - 50.0) < 0.01 && Math.Abs(bezHalf.Y - 50.0) < 0.01,
                    $"Sparkline laser orb must lock onto exact horizontal-tangent Cubic Bezier curve (expected y=70.625 at t=0.25, got {bezQuarter.Y})");

                var colNow = DateTimeOffset.UtcNow;
                var inspectedTarget = new TrackedDisplayItem
                {
                    Id = "conf-AI-icml27",
                    WatchKey = "conf:AI:ICML",
                    Category = TrackedCategory.ConferenceSubmission,
                    Abbr = "ICML",
                    FullName = "ICML",
                    Domain = CCFDomain.AI,
                    Rank = CCFRank.A,
                    MilestoneKind = MilestoneKind.PaperDeadline,
                    TargetDate = colNow.AddDays(10)
                };
                var collidingPersonal = new TrackedDisplayItem
                {
                    Id = "work-col-1",
                    WatchKey = "work:col-1",
                    Category = TrackedCategory.PersonalRevision,
                    Abbr = "TPAMI",
                    FullName = "Diffusive-KV",
                    Domain = CCFDomain.AI,
                    Rank = CCFRank.A,
                    MilestoneKind = MilestoneKind.PersonalRevision,
                    TargetDate = colNow.AddDays(12)
                };
                var sameWatchSibling = new TrackedDisplayItem
                {
                    Id = "conf-AI-icml27-reb",
                    WatchKey = "conf:AI:ICML",
                    Category = TrackedCategory.NotificationAndRebuttal,
                    Abbr = "ICML",
                    FullName = "ICML Rebuttal",
                    Domain = CCFDomain.AI,
                    Rank = CCFRank.A,
                    MilestoneKind = MilestoneKind.RebuttalDeadline,
                    TargetDate = colNow.AddDays(11)
                };
                var farFutureConf = new TrackedDisplayItem
                {
                    Id = "conf-DB-vldb27",
                    WatchKey = "conf:DB:VLDB",
                    Category = TrackedCategory.ConferenceSubmission,
                    Abbr = "VLDB",
                    FullName = "VLDB",
                    Domain = CCFDomain.DB,
                    Rank = CCFRank.A,
                    MilestoneKind = MilestoneKind.PaperDeadline,
                    TargetDate = colNow.AddDays(22)
                };
                var detectedCollisions = WorkspaceBackupAndCollisionEngine.DetectCollisions(
                    inspectedTarget,
                    new[] { inspectedTarget, collidingPersonal, sameWatchSibling, farFutureConf },
                    colNow);
                Expect(detectedCollisions.Count == 1 && detectedCollisions[0].OtherItemId == "work-col-1" && detectedCollisions[0].IsPersonalWork,
                    "Deadline Collision Radar must detect +-5d crunch-week collision while ignoring same-watchKey & >5d items");

                // Store Undo Snapshot, Edit Work Metadata, Cross-Platform Backup JSON, Keyboard Navigation & Filter Reset
                var v25Dir = Path.Combine(tmpDir, "v25-store");
                var v25Store = new PaperPulseStore(new PaperPulseDataService(v25Dir));
                var createdWork = v25Store.CreateResearchWork(
                    "Original Draft Title",
                    "ASPLOS",
                    CCFDomain.DS,
                    CCFRank.A,
                    SubmissionEventKind.Drafting,
                    colNow.AddDays(-2),
                    null,
                    null,
                    "init",
                    colNow.AddDays(20));

                v25Store.UpdateResearchWorkMetadata(
                    createdWork.Id,
                    "Refined CXL-Memory Title",
                    "OSDI",
                    CCFDomain.DS,
                    CCFRank.A,
                    colNow.AddDays(35));
                Expect(v25Store.ResearchWorks[0].Title == "Refined CXL-Memory Title" &&
                       v25Store.ResearchWorks[0].CurrentVenueAbbr == "OSDI" &&
                       v25Store.ResearchWorks[0].VenueTrailSummary == "OSDI",
                    "UpdateResearchWorkMetadata must rename work title, venue, and single-step drafting trail cleanly");

                v25Store.AppendJourneyEvent(
                    createdWork.Id,
                    SubmissionEventKind.MajorRevision,
                    colNow,
                    "TOCS",
                    CCFDomain.DS,
                    CCFRank.A,
                    "TOCS-26-99",
                    "R1: Minor, R2: Major",
                    "Add tail-latency benchmark",
                    colNow.AddDays(40));
                var secondEvId = v25Store.ResearchWorks[0].LatestEvent!.Id;
                v25Store.DeleteJourneyEvent(createdWork.Id, secondEvId);
                Expect(v25Store.ResearchWorks[0].Events.Count == 1 && v25Store.CanUndoDelete,
                    "DeleteJourneyEvent must arm Instant Undo Snapshot");
                var undoneEv = v25Store.UndoLastDelete();
                Expect(undoneEv && v25Store.ResearchWorks[0].Events.Count == 2 && !v25Store.CanUndoDelete,
                    "UndoLastDelete must restore deleted journey event losslessly");

                v25Store.DeleteResearchWork(createdWork.Id);
                Expect(v25Store.ResearchWorks.Count == 0 && v25Store.CanUndoDelete,
                    "DeleteResearchWork must remove work and arm Instant Undo Snapshot");
                var undoneWork = v25Store.UndoLastDelete();
                Expect(undoneWork && v25Store.ResearchWorks.Count == 1 && v25Store.ResearchWorks[0].Title == "Refined CXL-Memory Title",
                    "UndoLastDelete must restore deleted ResearchWorkProject with full multi-step history");

                v25Store.Preferences.WatchedVenueKeys.Add("conf:DS:OSDI");
                var backupJson = v25Store.ExportPortableBackupJson();
                Expect(backupJson.Contains("\"majorRevision\"", StringComparison.Ordinal),
                    "ExportPortableBackupJson must emit canonical camelCase event kind interoperable with macOS");

                var restoredStore = new PaperPulseStore(new PaperPulseDataService(Path.Combine(tmpDir, "v25-restored")));
                var imported = restoredStore.ImportPortableBackupJson(backupJson);
                Expect(imported.ImportedWorks == 1 &&
                       restoredStore.ResearchWorks[0].Events.Count == 2 &&
                       restoredStore.ResearchWorks[0].LatestEvent?.Kind == SubmissionEventKind.MajorRevision &&
                       restoredStore.Preferences.WatchedVenueKeys.Contains("conf:DS:OSDI"),
                    "ImportPortableBackupJson must restore works, events, and watched venues losslessly");

                var firstNav = v25Store.MoveKeyboardSelection(1);
                var secondNav = v25Store.MoveKeyboardSelection(1);
                Expect(firstNav != null && secondNav != null && v25Store.PinnedItem?.Id == secondNav.Id,
                    "MoveKeyboardSelection must step cleanly across visible expanded items and update PinnedItem");

                v25Store.SearchText = "nonexistent-xyz-query";
                v25Store.FocusOnlyDomain(CCFDomain.CG);
                Expect(v25Store.HasCustomFilterOrSearch, "HasCustomFilterOrSearch must detect narrow search/domain filter");
                v25Store.ResetAllFiltersAndSearch();
                Expect(!v25Store.HasCustomFilterOrSearch && v25Store.Preferences.EnabledDomains.Count == 10 && v25Store.Preferences.EnabledRanks.Count == 3,
                    "ResetAllFiltersAndSearch must restore empty search, all 10 CCF domains, and all 3 CCF tiers");

                // 7. V2.5 Adversarial Audit Regression Tests: Strict Calendar Date Bounds, Single-Digit Date Parsing, Local TimeZone Resolution, Stage-Aware QuickCommand Defaults, Sanitized Backup Import, Privacy Shield Toasts & ActiveSprint Undo Restore
                Expect(DeadlineTimeEngine.ParseDeadlineDate("2027-02-29", "AoE") == null &&
                       DeadlineTimeEngine.ParseDeadlineDate("2027-04-31 23:59:59", "UTC") == null &&
                       DeadlineTimeEngine.ParseDeadlineDate("2028-02-29", "UTC") != null,
                    "DeadlineTimeEngine must reject non-existent calendar dates (2027-02-29, 2027-04-31) while accepting leap-year 2028-02-29");

                var singleDigitParsed = DeadlineTimeEngine.ParseDeadlineDate("2027-5-1", "UTC+8");
                Expect(singleDigitParsed != null && DeadlineTimeEngine.FormatLocalDeadline(singleDigitParsed.Value, tzUtc8) == "2027-05-01 23:59",
                    "Single-digit month/day date-only string '2027-5-1' must parse cleanly to 2027-05-01 23:59");

                Expect(DeadlineTimeEngine.ParseTimeZone(TimeZoneInfo.Local.Id).BaseUtcOffset == TimeZoneInfo.Local.BaseUtcOffset,
                    "DeadlineTimeEngine.ParseTimeZone(TimeZoneInfo.Local.Id) must resolve directly to TimeZoneInfo.Local");

                var auditCatalog = new List<VenueCatalogEntry>
                {
                    new VenueCatalogEntry { Abbr = "TPAMI", Domain = CCFDomain.AI, Rank = CCFRank.A }
                };
                var cmdR1Def = QuickCommandParser.Parse("+ tpami r1", auditCatalog, colNow);
                var cmdR2Def = QuickCommandParser.Parse("+ tpami r2", auditCatalog, colNow);
                var cmdAbsSingle = QuickCommandParser.Parse("+ tpami r1 2027-5-1", auditCatalog, colNow);
                var r1Gap = cmdR1Def != null ? (int)Math.Round((cmdR1Def.Deadline - colNow).TotalDays) : 0;
                var r2Gap = cmdR2Def != null ? (int)Math.Round((cmdR2Def.Deadline - colNow).TotalDays) : 0;
                Expect(r1Gap >= 44 && r1Gap <= 46 && r2Gap >= 20 && r2Gap <= 22 && cmdAbsSingle != null && string.IsNullOrEmpty(cmdAbsSingle.Note),
                    "QuickCommandParser must use stage-aware follow-up defaults (R1 ~45d, R2 ~21d) and parse '2027-5-1' as deadline rather than note");

                const string dirtyBackupJson = @"
                {
                  ""schemaVersion"": 1,
                  ""exportedAtISO"": ""2026-12-22T12:00:00Z"",
                  ""platform"": ""macOS"",
                  ""watchedVenueKeys"": ["""", ""conf:AI:NeurIPS""],
                  ""enabledDomains"": [""ai""],
                  ""enabledRanks"": [""a""],
                  ""reminderLeadDays"": [-3, 0, 7, 7, 14, 999],
                  ""researchWorks"": [
                    {
                      ""id"": ""   "",
                      ""title"": ""Imported Dirty Work"",
                      ""currentVenueAbbr"": ""NeurIPS"",
                      ""domain"": ""AI"",
                      ""currentRank"": ""A"",
                      ""createdAtISO"": ""2026-12-01T00:00:00Z"",
                      ""isArchived"": false,
                      ""events"": [
                        { ""id"": ""dup-ev"", ""kind"": ""submitted"", ""timestampISO"": ""2026-12-01T00:00:00Z"", ""venueAbbr"": ""NeurIPS"", ""rank"": ""A"", ""note"": ""e1"" },
                        { ""id"": ""dup-ev"", ""kind"": ""majorRevision"", ""timestampISO"": ""2026-12-10T00:00:00Z"", ""venueAbbr"": ""NeurIPS"", ""rank"": ""A"", ""note"": ""e2"" }
                      ]
                    }
                  ]
                }";
                var dirtyPrefs = new UserPreferences();
                var dirtyWorks = new List<ResearchWorkProject>();
                WorkspaceBackupAndCollisionEngine.ImportBackupJson(dirtyBackupJson, dirtyPrefs, dirtyWorks);
                Expect(dirtyPrefs.ReminderLeadDays.SequenceEqual(new[] { 14, 7 }) &&
                       dirtyWorks.Count == 1 &&
                       !string.IsNullOrWhiteSpace(dirtyWorks[0].Id) &&
                       dirtyWorks[0].Events.Select(e => e.Id).Distinct().Count() == 2,
                    "WorkspaceBackupAndCollisionEngine must sanitize blank work IDs, duplicate event IDs, and out-of-range reminderLeadDays");

                v25Store.SelectAllRanks();
                v25Store.ToggleRankFilter(CCFRank.A);
                Expect(v25Store.Preferences.EnabledRanks.Count == 1 && v25Store.Preferences.EnabledRanks.Contains(CCFRank.A),
                    "ToggleRankFilter(CCFRank.A) from all 3 tiers must solo-focus CCF-A");
                v25Store.SelectAllRanks();

                v25Store.Preferences.PresentationPrivacyMode = true;
                const string secretTitle = "Confidential Zero-Day Kernel Exploit Manuscript";
                var secretWork = v25Store.CreateResearchWork(
                    secretTitle,
                    "CCS",
                    CCFDomain.SC,
                    CCFRank.A,
                    SubmissionEventKind.Submitted,
                    colNow,
                    null,
                    null,
                    "init",
                    colNow.AddDays(15));
                var createMasked = !(v25Store.ToastMessage?.Contains(secretTitle, StringComparison.Ordinal) ?? true) &&
                                   (v25Store.ToastMessage?.Contains("在投稿件", StringComparison.Ordinal) ?? false);
                v25Store.AppendJourneyEvent(secretWork.Id, SubmissionEventKind.Accepted, colNow, "CCS", CCFDomain.SC, CCFRank.A, null, null, "acc", colNow.AddDays(15));
                var acceptMasked = !(v25Store.ToastMessage?.Contains(secretTitle, StringComparison.Ordinal) ?? true) &&
                                   (v25Store.ToastMessage?.Contains("在投稿件", StringComparison.Ordinal) ?? false);
                v25Store.ToggleWorkArchived(secretWork.Id);
                var archiveMasked = !(v25Store.ToastMessage?.Contains(secretTitle, StringComparison.Ordinal) ?? true) &&
                                    (v25Store.ToastMessage?.Contains("在投稿件", StringComparison.Ordinal) ?? false);
                v25Store.ToggleWorkArchived(secretWork.Id);

                var secretItem = v25Store.PersonalRevisionItems.FirstOrDefault(x => x.WorkProject?.Id == secretWork.Id);
                Expect(secretItem != null, "Personal work item must exist in PersonalRevisionItems");
                if (secretItem != null)
                {
                    v25Store.ToggleActiveSprint(secretItem);
                    v25Store.ToggleSprintChecklistItem("abs");
                    Expect(v25Store.ActiveSprint?.CompletedCount == 1, "ActiveSprint must record checklist progress on personal work");

                    v25Store.DeleteResearchWork(secretWork.Id);
                    var deleteMasked = !(v25Store.ToastMessage?.Contains(secretTitle, StringComparison.Ordinal) ?? true) &&
                                       (v25Store.ToastMessage?.Contains("在投稿件", StringComparison.Ordinal) ?? false);
                    Expect(createMasked && acceptMasked && archiveMasked && deleteMasked,
                        "Privacy Shield must mask sensitive manuscript titles across create, accept, archive, and delete Toast banners");
                    Expect(v25Store.ActiveSprint == null, "Deleting sprinting personal work must clear ActiveSprint");

                    var restoredSprintWork = v25Store.UndoLastDelete();
                    Expect(restoredSprintWork &&
                           v25Store.ActiveSprint?.CompletedCount == 1 &&
                           v25Store.ActiveSprintItem?.WorkProject?.Id == secretWork.Id,
                        "UndoLastDelete must losslessly restore ActiveSprint configuration & checklist progress alongside deleted work");
                }
                v25Store.Preferences.PresentationPrivacyMode = false;

                // 7. Launch-at-Login Per-User Run Registry Store, CJK/Space Path Quoting & Portable .exe Relocation Self-Healing (100% Isolated In-Memory)
                Expect(!LaunchAtLoginService.IsRegistrableExecutablePath(@"C:\Program Files\dotnet\dotnet.exe") &&
                       !LaunchAtLoginService.IsRegistrableExecutablePath(@"C:\build\PaperPulse.Tests.exe") &&
                       LaunchAtLoginService.IsRegistrableExecutablePath(@"C:\Users\Scholar\我的科研工具 My Tools\PaperPulse.exe"),
                    "LaunchAtLoginService must block dotnet/test hosts while accepting paths with spaces and CJK characters");

                var memStartupStore = new InMemoryStartupRegistrationStore();
                var currentMockExe = @"C:\Users\Scholar\我的科研工具 My Tools\PaperPulse.exe";
                var launchSvc = new LaunchAtLoginService(memStartupStore, () => currentMockExe);
                var launchDataSvc = new PaperPulseDataService(Path.Combine(tmpDir, "launch-store"));
                var launchStore = new PaperPulseStore(launchDataSvc, launchSvc);

                var enabledOk = launchStore.SetLaunchAtLogin(true);
                Expect(enabledOk &&
                       launchStore.Preferences.LaunchAtLogin &&
                       launchSvc.IsCurrentlyRegistered() &&
                       launchSvc.RegisteredExecutablePath() == currentMockExe &&
                       memStartupStore.GetValue(LaunchAtLoginService.RegistryValueName) == $"\"{currentMockExe}\" --launched-at-login",
                    "SetLaunchAtLogin(true) must quote executable path with --launched-at-login and persist LaunchAtLogin preference");

                currentMockExe = @"D:\PortableApps\PaperPulse\PaperPulse.exe";
                var launchStoreReloaded = new PaperPulseStore(launchDataSvc, new LaunchAtLoginService(memStartupStore, () => currentMockExe));
                launchStoreReloaded.ReconcileLaunchAtLoginOnStartup();
                Expect(launchStoreReloaded.Preferences.LaunchAtLogin &&
                       launchStoreReloaded.LaunchAtLogin.RegisteredExecutablePath() == currentMockExe,
                    "ReconcileLaunchAtLoginOnStartup() must self-heal startup command when portable PaperPulse.exe moves folders");

                var disabledOk = launchStoreReloaded.SetLaunchAtLogin(false);
                Expect(disabledOk &&
                       !launchStoreReloaded.Preferences.LaunchAtLogin &&
                       !launchStoreReloaded.LaunchAtLogin.IsCurrentlyRegistered() &&
                       memStartupStore.GetValue(LaunchAtLoginService.RegistryValueName) == null,
                    "SetLaunchAtLogin(false) must remove startup registration entry and persist disabled state");

                var legacyPrefObj = System.Text.Json.JsonSerializer.Deserialize<UserPreferences>("{\"glassDarkness\":0.46}");
                Expect(legacyPrefObj != null && !legacyPrefObj.LaunchAtLogin,
                    "Legacy user_preferences.json without launchAtLogin field must deserialize cleanly to false");

                // 8. Anti-Jitter Row-2 -> Row-1 Hover Handoff & In-Place Detail Card Transition Policy
                var coldOpen = HoverTransitionPolicy.DecideDetailChoreography(null, "conf-row-2", wasDetailCardVisible: false, dynamicEffectsEnabled: true);
                var row2ToRow1 = HoverTransitionPolicy.DecideDetailChoreography("conf-row-2", "conf-row-1", wasDetailCardVisible: true, dynamicEffectsEnabled: true);
                Expect(coldOpen.ShouldPlayFullCardEntrance && !coldOpen.ShouldGlideChartInPlace &&
                       !row2ToRow1.ShouldPlayFullCardEntrance && row2ToRow1.ShouldGlideChartInPlace,
                    "Detail Card must play full entrance only when closed and stay rock-steady in-place when sliding Row 2 -> Row 1");

                Expect(!HoverTransitionPolicy.ShouldClearHoveredKeyAfterGrace("conferences-row1", "conferences-row2") &&
                       HoverTransitionPolicy.ShouldClearHoveredKeyAfterGrace("conferences-row2", "conferences-row2"),
                    "Row-2 exit grace check must preserve active hover once Row-1 claims focus");

                Expect(!HoverTransitionPolicy.ShouldDismissTransientDetail(false, "conferences-row1", false) &&
                       HoverTransitionPolicy.ShouldDismissTransientDetail(false, null, false),
                    "Transient Detail Card dismissal must stay blocked while cursor hovers any sidebar row");
            }
            finally
            {
                try { Directory.Delete(tmpDir, recursive: true); } catch { }
            }
        }
    }
}
