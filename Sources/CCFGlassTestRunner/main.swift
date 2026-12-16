import Foundation
import CCFGlassCore

@main
struct CCFGlassTestRunner {
    private static var passed = 0
    private static var failed = 0

    private static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            passed += 1
            print("  ✓ [PASS] \(message)")
        } else {
            failed += 1
            print("  ✗ [FAIL] \(message)")
        }
    }

    static func main() {
        print("=== Running CCFGlassCore Automated Verification Suite ===")

        // 1. AoE (UTC-12) -> Beijing Time (UTC+8)
        if let date = DeadlineTimeEngine.parseDeadlineDate("2027-01-11 23:59:59", timezone: "AoE"),
           let beijingTZ = TimeZone(secondsFromGMT: 8 * 3600) {
            let formatted = DeadlineTimeEngine.formatLocalDeadline(date, localTimeZone: beijingTZ)
            check(formatted == "2027-01-12 19:59", "AoE 2027-01-11 23:59:59 converts to 2027-01-12 19:59 Beijing Time (got \(formatted))")
        } else {
            check(false, "AoE deadline parsed non-nil")
        }

        // 2. Multi-stage conference lifecycle (Submission vs Decision Notification)
        let now = DeadlineTimeEngine.parseDeadlineDate("2026-12-16 08:00:00", timezone: "UTC")!
        let icse = RawConferenceVenue(
            title: "ICSE",
            description: "International Conference on Software Engineering",
            sub: "SE",
            rank: RawRankInfo(ccf: "A", core: "A*", thcpl: "A"),
            dblp: "icse",
            confs: [
                RawConferenceEdition(
                    year: 2027,
                    id: "icse27",
                    link: "https://conf.researchr.org/home/icse-2027",
                    timeline: [
                        RawTimelineNode(
                            abstract_deadline: "2026-06-23 23:59:59",
                            deadline: "2026-06-30 23:59:59",
                            rebuttal_deadline: "2026-09-25 23:59:59",
                            decision_deadline: "2026-12-18 23:59:59",
                            comment: "Research Track"
                        )
                    ],
                    timezone: "AoE",
                    date: "April 2027",
                    place: "Dublin, Ireland"
                )
            ]
        )
        let issta = RawConferenceVenue(
            title: "ISSTA",
            description: "International Symposium on Software Testing and Analysis",
            sub: "SE",
            rank: RawRankInfo(ccf: "A", core: "A", thcpl: "A"),
            dblp: "issta",
            confs: [
                RawConferenceEdition(
                    year: 2027,
                    id: "issta27",
                    link: "https://conf.researchr.org/home/issta-2027",
                    timeline: [
                        RawTimelineNode(
                            abstract_deadline: "2027-01-08 23:59:59",
                            deadline: "2027-01-11 23:59:59",
                            rebuttal_deadline: "2027-03-25 23:59:59",
                            decision_deadline: "2027-06-17 23:59:59"
                        )
                    ],
                    timezone: "AoE"
                )
            ]
        )

        let resolved = DeadlineTimeEngine.resolveConferenceItems(venues: [icse, issta], acceptanceMap: [:], now: now)
        check(resolved.notifications.count == 1 && resolved.notifications.first?.abbr == "ICSE",
              "ICSE 2027 routes to Notifications & Rebuttal after paper deadline passed")
        check(resolved.notifications.first?.milestoneKind == .decisionNotification,
              "ICSE 2027 active milestone is .decisionNotification (录用放榜)")
        check(resolved.notifications.first?.stages.count == 4,
              "ICSE 2027 retains all 4 lifecycle stages")
        check(resolved.submissions.count == 1 && resolved.submissions.first?.abbr == "ISSTA",
              "ISSTA 2027 routes to upcoming Conference Submissions")

        // 3. Bundled 10-Domain Seed Completeness
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let service = CCFDataService(storageDirectory: tempDir)
        let snapshot = service.loadInitialSnapshot()
        let confDomains = Set(snapshot.conferences.compactMap { CCFDomain(rawValue: $0.sub) })
        let journalDomains = Set(snapshot.journals.map(\.domain))

        check(snapshot.conferences.count >= 390, "Bundled 390+ CCF conferences (loaded \(snapshot.conferences.count))")
        check(snapshot.acceptanceMap.count >= 250, "Bundled 250+ acceptance rate histories (loaded \(snapshot.acceptanceMap.count))")
        check(snapshot.journals.count >= 95, "Bundled 95+ CCF core journals (loaded \(snapshot.journals.count))")
        check(!snapshot.specialIssues.isEmpty, "Bundled active Special Issue & Journal-First CFPs (loaded \(snapshot.specialIssues.count))")
        check(confDomains.count == 10, "All 10 CCF domains present in conferences")
        check(journalDomains.count == 10, "All 10 CCF domains present in journals")

        // 4. EMSE Special Issues HTML Parser (with <del> extended deadline)
        let sampleHTML = """
        <h2 id="open-calls-for-papers">Open calls for papers</h2>
        <ul>
          <li><a href="/special_issues/2026_SI_SECUTE.html">Software Security Testing (SECUTE)</a> (submit by <del>November 30, 2026 (AoE)</del> February 28, 2027)</li>
        </ul>
        """
        let parsedSI = CCFDataService.parseEMSESpecialIssuesHTML(sampleHTML)
        check(parsedSI.count == 1 && parsedSI.first?.deadline == "2027-02-28 23:59:59" && parsedSI.first?.isExtended == true,
              "EMSE HTML parser extracts extended deadline and flags isExtended=true")

        // 5. Feed Diff Detection
        var extendedICSE = icse
        extendedICSE = RawConferenceVenue(
            title: "ICSE",
            description: icse.description,
            sub: "SE",
            rank: icse.rank,
            dblp: "icse",
            confs: [
                RawConferenceEdition(
                    year: 2027,
                    id: "icse27",
                    link: "https://conf.researchr.org/home/icse-2027",
                    timeline: [
                        RawTimelineNode(
                            abstract_deadline: "2026-06-23 23:59:59",
                            deadline: "2026-07-07 23:59:59",
                            rebuttal_deadline: "2026-09-25 23:59:59",
                            decision_deadline: "2026-12-18 23:59:59"
                        )
                    ],
                    timezone: "AoE"
                )
            ]
        )
        let diffs = CCFDataService.detectFeedChanges(
            oldConfs: [icse],
            newConfs: [extendedICSE],
            oldSI: [],
            newSI: parsedSI,
            watchedKeys: ["conf:ICSE"]
        )
        check(diffs.count == 2, "Diff detector captures deadline extension + newly added Special Issue")

        // 5b. Full 391-conference feed diff handles duplicate cross-domain acronyms (e.g. SEC, FSE)
        let fullDiffs = CCFDataService.detectFeedChanges(
            oldConfs: snapshot.conferences,
            newConfs: snapshot.conferences,
            oldSI: snapshot.specialIssues,
            newSI: snapshot.specialIssues,
            watchedKeys: ["conf:SE:ICSE", "conf:SE:FSE"]
        )
        check(fullDiffs.isEmpty, "Full 391-conference diff runs cleanly with cross-domain duplicate acronyms (FSE/SEC)")

        // 6. RFC 5545 .ics Calendar Export
        if let sampleItem = resolved.submissions.first {
            let ics = CalendarExportService.generateICS(for: [sampleItem])
            check(ics.contains("BEGIN:VCALENDAR") && ics.contains("BEGIN:VEVENT") && ics.contains("TRIGGER:-P7D"),
                  "RFC 5545 .ics export generates valid VEVENT and VALARM entries")
        }

        // 7. V2 Resubmission Relay Engine (ICSE '27 Decision -> ISSTA '27 Submission + TOSEM Fallback)
        if let icseNotif = resolved.notifications.first {
            let tosemItem = TrackedDisplayItem(
                id: "j-tosem",
                watchKey: "journal:TOSEM",
                category: .coreJournal,
                abbr: "TOSEM",
                fullName: "ACM Transactions on Software Engineering and Methodology",
                yearLabel: nil,
                domain: .SE,
                rank: .A,
                coreRank: nil,
                thcplRank: nil,
                milestoneKind: .rollingJournal,
                roundComment: nil,
                targetDate: nil,
                rawTimezone: nil,
                place: nil,
                dateRangeText: nil,
                link: "https://dl.acm.org/journal/tosem",
                cfpLink: nil,
                publisher: "ACM",
                journalFirstNote: "ICSE / FSE Journal-First",
                cycleNote: nil,
                isExtended: false,
                stages: [],
                acceptanceHistory: [],
                openSpecialIssues: [],
                revisionTask: nil
            )
            let relayResult = ResubmissionRelayEngine.recommendRelayTargets(
                for: icseNotif,
                conferencePool: resolved.submissions,
                specialIssuePool: [],
                journalPool: [tosemItem]
            )
            check(relayResult.relays.contains(where: { $0.abbr == "ISSTA" && ($0.gapDaysAfterDecision ?? 0) >= 20 }),
                  "Plan B Relay recommends ISSTA 2027 (+24d buffer) right after ICSE 2027 decision")
            check(relayResult.relays.contains(where: { $0.abbr == "TOSEM" }),
                  "Plan B Relay appends CCF-A Journal-First TOSEM fallback")
        }

        // 8. V2 Quick Command Bar Parser ("+ tosem r1 45d 补充RQ3消融实验")
        let catalog: [(abbr: String, domain: CCFDomain, rank: CCFRank)] = [
            ("TOSEM", .SE, .A),
            ("TSE", .SE, .A),
            ("ESE (EMSE)", .SE, .B)
        ]
        let parsedCmd = QuickCommandParser.parse("+ tosem r1 45d 补充RQ3消融实验", venueCatalog: catalog, now: now)
        check(parsedCmd?.venueAbbr == "TOSEM" && parsedCmd?.rank == .A && parsedCmd?.stageLabel == "Major Revision (R1)",
              "Quick Command Bar parses '+ tosem r1 45d' into TOSEM [CCF A] Major Revision")
        check(parsedCmd?.note == "补充RQ3消融实验",
              "Quick Command Bar preserves trailing manuscript revision notes")

        // 9. V2 Hard Abstract Lock Warning & Ambient Micro-Ring Progress
        let nearAbstractNow = DeadlineTimeEngine.parseDeadlineDate("2027-01-07 12:00:00", timezone: "AoE")!
        if let isstaItem = resolved.submissions.first {
            check(DeadlineTimeEngine.hasHardAbstractLockWarning(isstaItem, from: nearAbstractNow),
                  "Hard Abstract Lock warns within 96h before abstract deadline when paper deadline follows")
            let ring = DeadlineTimeEngine.ambientRingProgress(to: isstaItem.targetDate!, from: now)
            check(ring.progress > 0.08 && ring.microText.hasSuffix("d"),
                  "Ambient Micro-Ring computes progress (\(String(format: "%.2f", ring.progress))) and label (\(ring.microText))")
        }

        // 10. Research Work Multi-Venue Submission Journey & Legacy Migration
        let legacyTask = CustomRevisionTask(
            title: "Agentic Program Repair",
            venueAbbr: "TOSEM",
            domain: .SE,
            rank: .A,
            stageLabel: "Major Revision (R1)",
            deadline: now.addingTimeInterval(30 * 86400),
            notes: "需补充 RQ3"
        )
        let migratedWork = ResearchWorkProject.migrate(from: legacyTask)
        check(migratedWork.title == "Agentic Program Repair" && migratedWork.latestEvent?.kind == .majorRevision,
              "Legacy CustomRevisionTask migrates losslessly into ResearchWorkProject")

        var journeyWork = ResearchWorkProject(
            title: "LLM4FL: Fault Localization",
            currentVenueAbbr: "ICSE",
            domain: .SE,
            currentRank: .A,
            createdAt: now.addingTimeInterval(-120 * 86400),
            events: [
                SubmissionJourneyEvent(
                    kind: .submitted,
                    timestamp: now.addingTimeInterval(-110 * 86400),
                    venueAbbr: "ICSE",
                    rank: .A,
                    manuscriptID: "#1402",
                    note: "Research Track 初稿投递"
                ),
                SubmissionJourneyEvent(
                    kind: .rejected,
                    timestamp: now.addingTimeInterval(-40 * 86400),
                    venueAbbr: "ICSE",
                    rank: .A,
                    reviewScores: "WA / WR / R",
                    note: "Reviewer 2 建议补充 Defects4J V2 对比"
                ),
                SubmissionJourneyEvent(
                    kind: .submitted,
                    timestamp: now.addingTimeInterval(-15 * 86400),
                    venueAbbr: "TOSEM",
                    rank: .A,
                    manuscriptID: "TOSEM-2026-089",
                    note: "重构实验后转投 TOSEM"
                ),
                SubmissionJourneyEvent(
                    kind: .accepted,
                    timestamp: now,
                    venueAbbr: "TOSEM",
                    rank: .A,
                    note: "正式录用"
                )
            ]
        )
        journeyWork.currentVenueAbbr = "TOSEM"
        check(journeyWork.venueTrailSummary == "ICSE ➔ TOSEM",
              "Venue trail captures cross-venue transfer path (got \(journeyWork.venueTrailSummary))")
        check(journeyWork.isAccepted && journeyWork.currentStatusText == "已录用 🎉",
              "Accepted state and celebration status badge resolve accurately")
        check(journeyWork.elapsedDays(to: now) >= 110,
              "Elapsed days tracks full research lifecycle span")

        print("=== Summary: \(passed) passed, \(failed) failed ===")
        if failed > 0 {
            exit(1)
        }
    }
}
