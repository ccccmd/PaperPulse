import Foundation
import PaperPulseCore

@main
@MainActor
struct PaperPulseTestRunner {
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
        print("=== Running PaperPulseCore Pan-CS Automated Verification Suite ===")

        // 1. Timezone Parsing Accuracy: AoE, PT (PST vs PDT), ET, CET, UTC+0800, & Dynamic Timezone Label
        if let aoeDate = DeadlineTimeEngine.parseDeadlineDate("2027-01-11 23:59:59", timezone: "AoE"),
           let beijingTZ = TimeZone(secondsFromGMT: 8 * 3600),
           let nyTZ = TimeZone(identifier: "America/New_York") {
            let formattedBJ = DeadlineTimeEngine.formatLocalDeadline(aoeDate, localTimeZone: beijingTZ)
            check(formattedBJ == "2027-01-12 19:59", "AoE 2027-01-11 23:59:59 -> 2027-01-12 19:59 UTC+8 (got \(formattedBJ))")
            check(DeadlineTimeEngine.localTimeZoneLabel(for: aoeDate, localTimeZone: beijingTZ) == "北京时间",
                  "UTC+8 renders '北京时间' prefix")
            let nyLabel = DeadlineTimeEngine.localTimeZoneLabel(for: aoeDate, localTimeZone: nyTZ)
            check(nyLabel.hasPrefix("本地时间"),
                  "Non-UTC+8 timezone renders dynamic '\(nyLabel)' instead of hardcoded '北京时间'")
        } else {
            check(false, "AoE deadline parsed non-nil")
        }

        if let ptWinter = DeadlineTimeEngine.parseDeadlineDate("2027-01-15 23:59:59", timezone: "PT"),
           let ptSummer = DeadlineTimeEngine.parseDeadlineDate("2027-07-15 23:59:59", timezone: "PT"),
           let utcTZ = TimeZone(secondsFromGMT: 0) {
            // PST = UTC-8 -> Jan 16 07:59 UTC; PDT = UTC-7 -> Jul 16 06:59 UTC (NOT AoE UTC-12!)
            let winterUTC = DeadlineTimeEngine.formatLocalDeadline(ptWinter, localTimeZone: utcTZ)
            let summerUTC = DeadlineTimeEngine.formatLocalDeadline(ptSummer, localTimeZone: utcTZ)
            check(winterUTC == "2027-01-16 07:59", "'PT' winter deadline resolves to America/Los_Angeles PST (UTC-8), got \(winterUTC)")
            check(summerUTC == "2027-07-16 06:59", "'PT' summer deadline resolves to America/Los_Angeles PDT (UTC-7), got \(summerUTC)")
        } else {
            check(false, "'PT' timezone deadlines parsed non-nil")
        }

        let compactTZ = DeadlineTimeEngine.parseTimeZone("UTC+0800")
        check(compactTZ.secondsFromGMT() == 8 * 3600, "Compact 'UTC+0800' parses to +8h offset")
        let outOfBoundsTZ = DeadlineTimeEngine.parseTimeZone("UTC+99")
        check(outOfBoundsTZ.secondsFromGMT() == -12 * 3600, "Invalid 'UTC+99' safely falls back to AoE (UTC-12)")

        // 2. SE-Neutral Defaults & Legacy 7-SE Watchlist Migration
        check(CCFDomain.allCases.map(\.rawValue) == ["DS", "NW", "SC", "SE", "DB", "CT", "CG", "AI", "HI", "MX"],
              "CCFDomain follows official CCF 1-10 catalog sequence (DS..MX)")
        let freshPrefs = UserPreferences()
        check(freshPrefs.watchedVenueKeys.isEmpty && freshPrefs.enabledDomains.count == 10,
              "Fresh UserPreferences has 0 hardcoded SE watched venues and all 10 domains enabled equally")

        let legacyJSON = """
        {
          "enabledDomains": ["SE","AI","SC","DB","DS","NW","CT","CG","HI","MX"],
          "enabledRanks": ["A","B","C"],
          "prioritizeSE": true,
          "watchedVenueKeys": ["conf:SE:ICSE","conf:SE:FSE","conf:SE:ASE","conf:SE:ISSTA","journal:TOSEM","journal:TSE","journal:ESE (EMSE)"]
        }
        """.data(using: .utf8)!
        if let migratedPrefs = try? JSONDecoder().decode(UserPreferences.self, from: legacyJSON) {
            check(migratedPrefs.watchedVenueKeys.isEmpty,
                  "Legacy untouched 7-SE default watchlist auto-migrates cleanly to empty neutral watchlist")
        } else {
            check(false, "Legacy user_preferences.json decodes backwards-compatibly")
        }

        // 3. Multi-Stage & Multi-Cycle Conference Resolution + TBD Non-Leakage
        let now = DeadlineTimeEngine.parseDeadlineDate("2026-12-16 08:00:00", timezone: "UTC")!
        let cvpr = RawConferenceVenue(
            title: "CVPR",
            description: "IEEE/CVF Conference on Computer Vision and Pattern Recognition",
            sub: "AI",
            rank: RawRankInfo(ccf: "A", core: "A*", thcpl: "A"),
            dblp: "cvpr",
            confs: [
                RawConferenceEdition(
                    year: 2027,
                    id: "cvpr27",
                    link: "https://cvpr.thecvf.com/Conferences/2027",
                    timeline: [
                        RawTimelineNode(
                            abstract_deadline: "2026-11-10 23:59:59",
                            deadline: "2026-11-16 23:59:59",
                            rebuttal_deadline: "2027-02-01 23:59:59",
                            decision_deadline: "2027-02-25 23:59:59"
                        )
                    ],
                    timezone: "AoE",
                    date: "June 22-24, 2027",
                    place: "Seattle, WA, USA"
                )
            ],
            conference_key: "AI/cvpr"
        )
        let ccsMultiCycle = RawConferenceVenue(
            title: "CCS",
            description: "ACM Conference on Computer and Communications Security",
            sub: "SC",
            rank: RawRankInfo(ccf: "A", core: "A*", thcpl: "A"),
            dblp: "ccs",
            confs: [
                RawConferenceEdition(
                    year: 2027,
                    id: "ccs27",
                    link: "https://www.sigsac.org/ccs/CCS2027/",
                    timeline: [
                        RawTimelineNode(
                            abstract_deadline: "2027-01-07 23:59:59",
                            deadline: "2027-01-14 23:59:59",
                            rebuttal_deadline: "2027-03-09 23:59:59",
                            decision_deadline: "2027-04-06 23:59:59",
                            comment: "Cycle 1"
                        ),
                        RawTimelineNode(
                            abstract_deadline: "2027-04-22 23:59:59",
                            deadline: "2027-04-29 23:59:59",
                            rebuttal_deadline: "2027-06-21 23:59:59",
                            decision_deadline: "2027-07-20 23:59:59",
                            comment: "Cycle 2"
                        )
                    ],
                    timezone: "AoE"
                )
            ],
            conference_key: "SC/ccs"
        )
        let tbdFutureConf = RawConferenceVenue(
            title: "SIGMOD",
            description: "ACM SIGMOD Conference",
            sub: "DB",
            rank: RawRankInfo(ccf: "A"),
            dblp: "sigmod",
            confs: [
                RawConferenceEdition(
                    year: 2028,
                    id: "sigmod28",
                    timeline: [
                        RawTimelineNode(deadline: "TBD", decision_deadline: "2027-09-01 23:59:59")
                    ],
                    timezone: "AoE"
                )
            ],
            conference_key: "DB/sigmod"
        )

        let resolved = DeadlineTimeEngine.resolveConferenceItems(
            venues: [cvpr, ccsMultiCycle, tbdFutureConf],
            acceptanceMap: [:],
            now: now
        )
        check(resolved.notifications.count == 1 && resolved.notifications.first?.abbr == "CVPR",
              "CVPR 2027 routes to Notifications & Rebuttal after paper deadline passed (TBD SIGMOD does NOT leak)")
        check(resolved.notifications.first?.milestoneKind == .rebuttalDeadline && resolved.notifications.first?.stages.count == 4,
              "CVPR 2027 active milestone is .rebuttalDeadline and retains all 4 lifecycle stages")
        check(resolved.submissions.count == 2 && resolved.submissions.allSatisfy({ $0.abbr == "CCS" }),
              "Multi-cycle CCS 2027 preserves BOTH Cycle 1 and Cycle 2 upcoming submission deadlines")
        check(resolved.submissions.first?.milestoneKind == .abstractDeadline,
              "CCS 2027 Cycle 1 consistently tracks earlier abstract registration deadline before abstract closes")

        // 4. Bundled 10-Domain Seed Completeness & Cross-Domain Acronym Disambiguation (SC/fse vs SE/fse)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("paperpulse-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let service = CCFDataService(storageDirectory: tempDir)
        let snapshot = service.loadInitialSnapshot()
        let confDomains = Set(snapshot.conferences.compactMap { CCFDomain(rawValue: $0.sub) })
        let journalDomains = Set(snapshot.journals.map(\.domain))
        let siDomains = Set(snapshot.specialIssues.map(\.domain))

        check(snapshot.conferences.count >= 390, "Bundled 390+ CCF conferences (loaded \(snapshot.conferences.count))")
        check(snapshot.acceptanceMap.count >= 300, "Bundled 300+ collision-free acceptance histories (loaded \(snapshot.acceptanceMap.count))")
        check(snapshot.journals.count >= 145, "Bundled 145+ balanced CCF core journals across all 10 domains (loaded \(snapshot.journals.count))")
        check(confDomains.count == 10, "All 10 CCF domains present in conferences")
        check(journalDomains.count == 10, "All 10 CCF domains present in journals")
        check(siDomains.count == 10, "All 10 CCF domains have active Special Issue / Periodic Journal-Track entries")

        let scFSE = snapshot.acceptanceMap["sc/fse"]?.last?.submitted ?? 0
        let seFSE = snapshot.acceptanceMap["se/fse"]?.last?.submitted ?? 0
        check(scFSE > 0 && seFSE > 0 && scFSE != seFSE,
              "Cross-domain FSE acceptance histories disambiguated via conference_key (SC/fse=\(scFSE) vs SE/fse=\(seFSE))")

        // 5. Deterministic Slug ID in Special Issue HTML Parser & Domain-Neutral Feed Diff
        let sampleHTML = """
        <h2 id="open-calls-for-papers">Open calls for papers</h2>
        <ul>
          <li><a href="/special_issues/2026_SI_SECUTE.html">Software Security Testing (SECUTE)</a> (submit by <del>November 30, 2026 (AoE)</del> February 28, 2027)</li>
        </ul>
        """
        let parsedSI = CCFDataService.parseEMSESpecialIssuesHTML(sampleHTML)
        check(parsedSI.first?.id == "si-emse-2026-si-secute" && parsedSI.first?.isExtended == true,
              "Special Issue HTML parser generates deterministic slug ID 'si-emse-2026-si-secute' matching Python seed")

        let unmonitoredSEConf = RawConferenceVenue(
            title: "SANER",
            sub: "SE",
            rank: RawRankInfo(ccf: "B"),
            confs: [RawConferenceEdition(year: 2027, id: "saner27", timeline: [RawTimelineNode(deadline: "2026-10-15 23:59:59")])]
        )
        let updatedUnmonitoredSEConf = RawConferenceVenue(
            title: "SANER",
            sub: "SE",
            rank: RawRankInfo(ccf: "B"),
            confs: [RawConferenceEdition(year: 2027, id: "saner27", timeline: [RawTimelineNode(deadline: "2026-10-29 23:59:59")])]
        )
        let neutralDiffs = CCFDataService.detectFeedChanges(
            oldConfs: [unmonitoredSEConf],
            newConfs: [updatedUnmonitoredSEConf],
            oldSI: [],
            newSI: [],
            watchedKeys: [],
            enabledDomains: [.AI]
        )
        check(neutralDiffs.isEmpty, "FeedDiffNotice gives zero preferential treatment to unwatched SE CCF-B conferences")

        // 6. RFC 5545 .ics Export (75-Octet UTF-8 CJK-Safe Line Folding & Duplicate UID Protection)
        if let sampleItem = resolved.submissions.first {
            let ics = CalendarExportService.generateICS(for: [sampleItem, sampleItem])
            let rawLines = ics.components(separatedBy: "\r\n").filter { !$0.isEmpty }
            let allUnder75Octets = rawLines.allSatisfy { $0.utf8.count <= 75 }
            let eventCount = rawLines.filter { $0 == "BEGIN:VEVENT" }.count
            check(allUnder75Octets && eventCount == 1 && ics.contains("PaperPulse"),
                  "RFC 5545 .ics export enforces <=75 UTF-8 octets per line, deduplicates VEVENT UIDs, and stamps PaperPulse PRODID")
        }

        // 7. Plan B Resubmission Relay Engine (Pan-CS Domain Matching)
        let eccvAfterCVPR = RawConferenceVenue(
            title: "ICCV",
            description: "IEEE/CVF International Conference on Computer Vision",
            sub: "AI",
            rank: RawRankInfo(ccf: "A"),
            confs: [
                RawConferenceEdition(
                    year: 2027,
                    id: "iccv27",
                    timeline: [RawTimelineNode(deadline: "2027-03-18 23:59:59")],
                    timezone: "AoE"
                )
            ],
            conference_key: "AI/iccv"
        )
        let aiResolved = DeadlineTimeEngine.resolveConferenceItems(venues: [cvpr, eccvAfterCVPR], acceptanceMap: [:], now: now)
        if let cvprNotif = aiResolved.notifications.first {
            let tpamiItem = TrackedDisplayItem(
                id: "j-tpami",
                watchKey: "journal:TPAMI",
                category: .coreJournal,
                abbr: "TPAMI",
                fullName: "IEEE Transactions on Pattern Analysis and Machine Intelligence",
                yearLabel: nil,
                domain: .AI,
                rank: .A,
                coreRank: nil,
                thcplRank: nil,
                milestoneKind: .rollingJournal,
                roundComment: nil,
                targetDate: nil,
                rawTimezone: nil,
                place: nil,
                dateRangeText: nil,
                link: "https://www.computer.org/csdl/journal/tp",
                cfpLink: nil,
                publisher: "IEEE",
                journalFirstNote: nil,
                cycleNote: nil,
                isExtended: false,
                stages: [],
                acceptanceHistory: [],
                openSpecialIssues: [],
                revisionTask: nil
            )
            let relayResult = ResubmissionRelayEngine.recommendRelayTargets(
                for: cvprNotif,
                conferencePool: aiResolved.submissions,
                specialIssuePool: [],
                journalPool: [tpamiItem]
            )
            check(relayResult.relays.contains(where: { $0.abbr == "ICCV" }) &&
                  relayResult.relays.contains(where: { $0.abbr == "TPAMI" }),
                  "Plan B Relay recommends ICCV (+21d after CVPR decision) + CCF-A rolling journal TPAMI")
        }

        // 8. Quick Command Bar Parser: Exact-Match Non-Hijacking ("+ is") & Alias Matching ("+ jcscw" / "+ emse")
        let catalog: [(abbr: String, domain: CCFDomain, rank: CCFRank)] = [
            ("ISSTA", .SE, .A),
            ("IST", .SE, .B),
            ("IS", .DB, .B),
            ("TPAMI", .AI, .A),
            ("CSCW (JCSCW)", .HI, .B),
            ("ESE (EMSE)", .SE, .B)
        ]
        let parsedIS = QuickCommandParser.parse("+ is r2 21d", venueCatalog: catalog, now: now)
        check(parsedIS?.venueAbbr == "IS" && parsedIS?.domain == .DB && parsedIS?.eventKind == .minorRevision,
              "Quick Command '+ is r2 21d' matches exact DB journal 'IS' without prefix-hijacking by 'ISSTA'")
        let parsedAlias = QuickCommandParser.parse("+ jcscw r1 45d 补充用户访谈分析", venueCatalog: catalog, now: now)
        check(parsedAlias?.venueAbbr == "CSCW (JCSCW)" && parsedAlias?.domain == .HI && parsedAlias?.note == "补充用户访谈分析",
              "Quick Command '+ jcscw' resolves parenthesized alias 'CSCW (JCSCW)' in HI domain")

        // 9. Hard Abstract Lock Warning (Only when abstract < paper deadline) & Multi-Venue Research Work Journey
        let nearCCSAbstractNow = DeadlineTimeEngine.parseDeadlineDate("2027-01-05 12:00:00", timezone: "AoE")!
        if let ccsCycle1 = resolved.submissions.first {
            check(DeadlineTimeEngine.hasHardAbstractLockWarning(ccsCycle1, from: nearCCSAbstractNow),
                  "Hard Abstract Lock warns within 96h before CCS Cycle 1 abstract cutoff")
        }

        var journeyWork = ResearchWorkProject(
            title: "GraphRAG: Efficient Knowledge-Intensive Retrieval",
            currentVenueAbbr: "TPAMI",
            domain: .AI,
            currentRank: .A,
            createdAt: now.addingTimeInterval(-120 * 86400),
            events: [
                SubmissionJourneyEvent(
                    kind: .submitted,
                    timestamp: now.addingTimeInterval(-110 * 86400),
                    venueAbbr: "NeurIPS",
                    rank: .A,
                    manuscriptID: "#4812",
                    note: "Main Track 初稿投递"
                ),
                SubmissionJourneyEvent(
                    kind: .rejected,
                    timestamp: now.addingTimeInterval(-40 * 86400),
                    venueAbbr: "NeurIPS",
                    rank: .A,
                    reviewScores: "Borderline",
                    note: "扩充理论分析后转投顶刊"
                ),
                SubmissionJourneyEvent(
                    kind: .submitted,
                    timestamp: now.addingTimeInterval(-15 * 86400),
                    venueAbbr: "TPAMI",
                    rank: .A,
                    manuscriptID: "TPAMI-26-2194",
                    note: "正式转投 IEEE TPAMI"
                ),
                SubmissionJourneyEvent(
                    kind: .accepted,
                    timestamp: now,
                    venueAbbr: "TPAMI",
                    rank: .A,
                    note: "正式录用"
                )
            ]
        )
        journeyWork.currentVenueAbbr = "TPAMI"
        check(journeyWork.venueTrailSummary == "NeurIPS ➔ TPAMI" && journeyWork.isAccepted,
              "Multi-venue ResearchWorkProject captures cross-venue transfer 'NeurIPS ➔ TPAMI' and accepted status")

        // 13. Cross-Platform Motion Physics, ECG Oscilloscope Curve & Celebration Confetti Tests
        let rPeak = MotionEffectsMath.ecgNormalizedY(at: 0.43)
        let baseline = abs(MotionEffectsMath.ecgNormalizedY(at: 0.02))
        check(rPeak < -0.90 && baseline < 0.02,
              "ECG oscilloscope waveform produces sharp R-wave spike (\(String(format: "%.2f", rPeak))) over calm baseline")

        let headGlow = MotionEffectsMath.ecgPhosphorIntensity(sampleX: 0.49, headPhase: 0.50)
        let farTrail = MotionEffectsMath.ecgPhosphorIntensity(sampleX: 0.90, headPhase: 0.50)
        check(headGlow > 0.90 && farTrail == 0.0,
              "ECG phosphor trail decays monotonically behind sweeping head with zero wrap-ahead leakage")

        let seeds = MotionEffectsMath.generateCelebrationSeeds(count: 38, burstToken: 3)
        let midFrame = MotionEffectsMath.evaluateParticle(seeds[0], elapsed: 0.35, canvasWidth: 700, canvasHeight: 700)
        let expiredFrame = MotionEffectsMath.evaluateParticle(seeds[0], elapsed: 1.60, canvasWidth: 700, canvasHeight: 700)
        check(seeds.count == 38 && (midFrame?.opacity ?? 0) > 0.7 && expiredFrame == nil,
              "Celebration foil confetti generates 38 deterministic 3D particles and self-terminates cleanly after \(MotionEffectsMath.celebrationDuration)s")

        // 14. Academic Pulse Calendar Engine (AoE -> UTC+8 Day Bucketing, Watched 4-Stage Dedup, Personal Submission History & Scope Filtering)
        let tzShanghai = TimeZone(secondsFromGMT: 8 * 3600)!
        let aoeDeadline = DeadlineTimeEngine.parseDeadlineDate("2026-08-01 23:59:59", timezone: "AoE")!
        let localDay = CalendarDayKey(date: aoeDeadline, timeZone: tzShanghai)
        check(localDay == CalendarDayKey(year: 2026, month: 8, day: 2),
              "AoE deadline 2026-08-01 23:59:59 buckets accurately into UTC+8 local calendar day 2026-08-02")

        let prevDec = AcademicCalendarEngine.stepMonth(year: 2026, month: 1, delta: -1)
        let nextJan = AcademicCalendarEngine.stepMonth(year: 2026, month: 12, delta: 1)
        check(prevDec.year == 2025 && prevDec.month == 12 && nextJan.year == 2027 && nextJan.month == 1,
              "AcademicCalendarEngine.stepMonth rolls cleanly across Dec <-> Jan year boundaries")

        let calNow = DeadlineTimeEngine.parseDeadlineDate("2026-08-10 12:00:00", timezone: "UTC+8")!
        let dAbs = DeadlineTimeEngine.parseDeadlineDate("2026-08-04 23:59:59", timezone: "UTC+8")!
        let dPap = DeadlineTimeEngine.parseDeadlineDate("2026-08-11 23:59:59", timezone: "UTC+8")!
        let dReb = DeadlineTimeEngine.parseDeadlineDate("2026-08-20 23:59:59", timezone: "UTC+8")!
        let dDec = DeadlineTimeEngine.parseDeadlineDate("2026-08-28 23:59:59", timezone: "UTC+8")!
        let watchedConf = TrackedDisplayItem(
            id: "conf-sub-DS-osdi26",
            watchKey: "conf:DS:OSDI",
            category: .conferenceSubmission,
            abbr: "OSDI",
            fullName: "USENIX Symposium on Operating Systems Design and Implementation",
            yearLabel: "2026",
            domain: .DS,
            rank: .A,
            coreRank: "A*",
            thcplRank: "A",
            milestoneKind: .paperDeadline,
            roundComment: nil,
            targetDate: dPap,
            rawTimezone: "UTC+8",
            place: "Seattle",
            dateRangeText: nil,
            link: "https://www.usenix.org/",
            cfpLink: nil,
            publisher: nil,
            journalFirstNote: nil,
            cycleNote: nil,
            isExtended: false,
            stages: [
                LifecycleStagePoint(kind: .abstractDeadline, label: "摘要", date: dAbs, isCompleted: true, isCurrent: false),
                LifecycleStagePoint(kind: .paperDeadline, label: "全文", date: dPap, isCompleted: false, isCurrent: true),
                LifecycleStagePoint(kind: .rebuttalDeadline, label: "Rebuttal", date: dReb, isCompleted: false, isCurrent: false),
                LifecycleStagePoint(kind: .decisionNotification, label: "放榜", date: dDec, isCompleted: false, isCurrent: false)
            ],
            acceptanceHistory: [],
            openSpecialIssues: [],
            revisionTask: nil
        )
        let calWork = ResearchWorkProject(
            title: "CXL-KVCache",
            currentVenueAbbr: "TPAMI",
            domain: .AI,
            currentRank: .A,
            nextDeadline: DeadlineTimeEngine.parseDeadlineDate("2026-08-25 23:59:59", timezone: "UTC+8"),
            createdAt: dAbs,
            events: [
                SubmissionJourneyEvent(kind: .submitted, timestamp: dAbs, venueAbbr: "NeurIPS", rank: .A, note: "初投"),
                SubmissionJourneyEvent(kind: .accepted, timestamp: DeadlineTimeEngine.parseDeadlineDate("2026-08-18 10:00:00", timezone: "UTC+8")!, venueAbbr: "TPAMI", rank: .A, note: "录用")
            ]
        )

        let snapAll = AcademicCalendarEngine.buildSnapshot(
            year: 2026,
            month: 8,
            selectedDay: CalendarDayKey(year: 2026, month: 8, day: 18),
            scope: .all,
            watchedVenueKeys: ["conf:DS:OSDI"],
            conferences: [watchedConf],
            notifications: [watchedConf], // duplicate must deduplicate cleanly
            specialIssues: [],
            fallbackOverviewItems: [],
            researchWorks: [calWork],
            now: calNow,
            timeZone: tzShanghai
        )
        check(snapAll.cells.count == 42 && snapAll.watchedMonthCount == 4 && snapAll.personalMonthCount == 3,
              "CalendarViewSnapshot builds 42-cell month grid with 4 deduplicated watched conference stages + 3 personal submission nodes")

        let aug18Cell = snapAll.cells.first(where: { $0.dayKey == CalendarDayKey(year: 2026, month: 8, day: 18) })
        check(aug18Cell?.hasAcceptedCelebration == true && snapAll.selectedDayEntries.count == 1,
              "Accepted paper milestone lights up golden celebration aura on 2026-08-18 calendar cell")

        let snapWatchedOnly = AcademicCalendarEngine.buildSnapshot(
            year: 2026, month: 8, selectedDay: CalendarDayKey(year: 2026, month: 8, day: 11),
            scope: .watchedVenues, watchedVenueKeys: ["conf:DS:OSDI"],
            conferences: [watchedConf], notifications: [], specialIssues: [], fallbackOverviewItems: [],
            researchWorks: [calWork], now: calNow, timeZone: tzShanghai
        )
        let snapPersonalOnly = AcademicCalendarEngine.buildSnapshot(
            year: 2026, month: 8, selectedDay: CalendarDayKey(year: 2026, month: 8, day: 18),
            scope: .personalSubmissions, watchedVenueKeys: ["conf:DS:OSDI"],
            conferences: [watchedConf], notifications: [], specialIssues: [], fallbackOverviewItems: [],
            researchWorks: [calWork], now: calNow, timeZone: tzShanghai
        )
        check(snapWatchedOnly.watchedMonthCount == 4 && snapWatchedOnly.personalMonthCount == 0 &&
              snapPersonalOnly.watchedMonthCount == 0 && snapPersonalOnly.personalMonthCount == 3,
              "Calendar scope filter cleanly isolates Watched Conferences (4) vs Personal Submissions (3)")

        // 15. Multi-Monitor Menu Bar Summon, Fitts Top-Edge Boundary, 58pt Rail Seam Ownership, Desktop-Pin Elevation & Unplug Recovery
        let monA = MonitorBoundsSnapshot(
            id: "mon-laptop",
            fullFrame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 40, width: 1440, height: 835)
        )
        let monB = MonitorBoundsSnapshot(
            id: "mon-ext4k",
            fullFrame: CGRect(x: 1440, y: 0, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 1440, y: 0, width: 2560, height: 1415)
        )
        let monLower = MonitorBoundsSnapshot(
            id: "mon-lower",
            fullFrame: CGRect(x: 0, y: -1080, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: -1080, width: 1920, height: 1055)
        )
        let multiScreens = [monA, monB, monLower]

        // 15a. Fitts's Law top-pixel menu bar click (y == fullFrame.maxY == 1440, where CGRect.contains returns false!)
        let topEdgeClickB = MultiMonitorPlacementEngine.resolveScreen(
            forPoint: CGPoint(x: 2800, y: 1440),
            in: multiScreens,
            preferTopEdgeOwnerOnTie: true
        )
        let stackedSeamMenuClickLower = MultiMonitorPlacementEngine.resolveScreen(
            forPoint: CGPoint(x: 600, y: 0),
            in: multiScreens,
            preferTopEdgeOwnerOnTie: true
        )
        check(topEdgeClickB?.id == "mon-ext4k" && stackedSeamMenuClickLower?.id == "mon-lower",
              "Menu bar top-edge Fitts click (y == maxY) & vertical seam click resolve to exact clicked display")

        // 15b. 58pt collapsed rail at x=[1450, 1508] on monB while 676pt outer transparent canvas center (x=1182) is on monA
        let railOnSeamRect = MultiMonitorPlacementEngine.visibleMainIslandRectAppKit(
            windowOrigin: CGPoint(x: 844, y: 500),
            canvasSize: CGSize(width: 676, height: 690),
            horizontalPad: 12,
            islandWidth: 58,
            islandHeight: 564,
            flipDetailToLeft: true,
            isEdgeTucked: false
        )
        let resolvedRailScreen = MultiMonitorPlacementEngine.resolveScreen(forVisibleIsland: railOnSeamRect, in: multiScreens)
        check(Int(railOnSeamRect.minX) == 1450 && resolvedRailScreen?.id == "mon-ext4k",
              "58pt collapsed rail inside 676pt transparent canvas resolves to mon-ext4k by visible island rather than outer canvas center")

        // 15c. Clicking Menu Bar on Monitor B while panel is visible on Monitor A MUST summon & relocate to Monitor B (never hide!)
        let islandOnA = CGRect(x: 18, y: 180, width: 332, height: 656)
        let crossMonitorDecision = MultiMonitorPlacementEngine.decideSummonOrHide(
            isPanelVisible: true,
            isEdgeTucked: false,
            pinMode: .alwaysOnTop,
            isTemporarilyRaisedAboveWindows: false,
            currentIslandRect: islandOnA,
            targetScreen: monB
        )
        check(crossMonitorDecision == .summonToScreen(targetScreenID: "mon-ext4k", shouldRelocate: true, shouldRaiseAboveWindows: false),
              "Clicking Menu Bar on Display B while panel is on Display A summons & migrates panel to Display B instead of hiding")

        let relocatedToB = MultiMonitorPlacementEngine.computeSafeWindowOriginAppKit(
            currentWindowOrigin: CGPoint(x: 6, y: 168),
            previousScreen: monA,
            targetScreen: monB,
            canvasSize: CGSize(width: 676, height: 690),
            horizontalPad: 12,
            dockedEdgeGap: 6,
            islandWidth: 332,
            islandHeight: 656,
            hasOpenDetailCard: false,
            edgeDockSide: .right,
            currentFlipDetailToLeft: false
        )
        let islandAfterRelocateB = MultiMonitorPlacementEngine.visibleMainIslandRectAppKit(
            windowOrigin: relocatedToB.origin,
            canvasSize: CGSize(width: 676, height: 690),
            horizontalPad: 12,
            islandWidth: 332,
            islandHeight: 656,
            flipDetailToLeft: relocatedToB.flipDetailToLeft,
            isEdgeTucked: false
        )
        let secondClickOnB = MultiMonitorPlacementEngine.decideSummonOrHide(
            isPanelVisible: true,
            isEdgeTucked: false,
            pinMode: .alwaysOnTop,
            isTemporarilyRaisedAboveWindows: false,
            currentIslandRect: islandAfterRelocateB,
            targetScreen: monB
        )
        check(MultiMonitorPlacementEngine.isIslandClearlyVisible(islandRect: islandAfterRelocateB, on: monB, minimumFraction: 0.99) &&
              secondClickOnB == .hideToMenuBar,
              "Relocated island sits 100% inside Display B visibleFrame and hides cleanly on second same-screen click")

        // 15d. Desktop-Pinned mode covered by windows elevates on first menu bar click, then hides on second click
        let desktopPinnedFirstClick = MultiMonitorPlacementEngine.decideSummonOrHide(
            isPanelVisible: true,
            isEdgeTucked: false,
            pinMode: .desktopPinned,
            isTemporarilyRaisedAboveWindows: false,
            currentIslandRect: islandAfterRelocateB,
            targetScreen: monB
        )
        let desktopPinnedSecondClick = MultiMonitorPlacementEngine.decideSummonOrHide(
            isPanelVisible: true,
            isEdgeTucked: false,
            pinMode: .desktopPinned,
            isTemporarilyRaisedAboveWindows: true,
            currentIslandRect: islandAfterRelocateB,
            targetScreen: monB
        )
        check(desktopPinnedFirstClick == .summonToScreen(targetScreenID: "mon-ext4k", shouldRelocate: false, shouldRaiseAboveWindows: true) &&
              desktopPinnedSecondClick == .hideToMenuBar,
              "Desktop-pinned panel buried under normal windows elevates to front on Menu Bar click instead of silently hiding")

        // 15e. Internal multi-monitor seam protection: cursor deep on Monitor B must never falsely untuck handle on Monitor A's right seam
        let seamNoiseOnAdjacentMonitor = MultiMonitorPlacementEngine.evaluateTuckedEdgeCursorZone(
            cursor: CGPoint(x: 2100, y: 460),
            dockedScreenVisibleFrame: monA.visibleFrame,
            side: .right,
            flipDetailToLeft: true,
            handleVerticalRange: 400...532
        )
        let trueEdgeHover = MultiMonitorPlacementEngine.evaluateTuckedEdgeCursorZone(
            cursor: CGPoint(x: 1436, y: 460),
            dockedScreenVisibleFrame: monA.visibleFrame,
            side: .right,
            flipDetailToLeft: true,
            handleVerticalRange: 400...532
        )
        check(!seamNoiseOnAdjacentMonitor.shouldAnticipate && !seamNoiseOnAdjacentMonitor.shouldUntuck &&
              trueEdgeHover.shouldAnticipate && trueEdgeHover.shouldUntuck,
              "Multi-monitor internal seam bounds prevent adjacent-screen cursor movement from falsely untucking docked edge handle")

        // 16. V2.5 4-Role Audit Enhancements: Bezier Laser Curve Lock, +-5d Collision Radar, Portable Cross-Platform Backup, Instant Undo, Metadata Edit & Keyboard Nav
        let bezQuarter = MotionEffectsMath.horizontalTangentBezierPoint(p0X: 0, p0Y: 80, p1X: 100, p1Y: 20, t: 0.25)
        let bezHalf = MotionEffectsMath.sparklineBezierPoint(points: [(0, 80), (100, 20)], progress: 0.50)
        // Linear chord at t=0.25 would be y=65.0; true horizontal-tangent cubic Bezier is y=70.625 (>5pt difference!)
        check(abs(bezQuarter.y - 70.625) < 0.01 && abs((bezHalf?.x ?? 0) - 50.0) < 0.01 && abs((bezHalf?.y ?? 0) - 50.0) < 0.01,
              "Sparkline laser orb locks onto exact horizontal-tangent Cubic Bezier curve (y=70.625 at t=0.25 vs detached 65.0 chord)")

        let colNow = Date()
        let inspectedTarget = TrackedDisplayItem(
            id: "conf-AI-icml27",
            watchKey: "conf:AI:ICML",
            category: .conferenceSubmission,
            abbr: "ICML",
            fullName: "International Conference on Machine Learning",
            yearLabel: "2027",
            domain: .AI,
            rank: .A,
            coreRank: "A*",
            thcplRank: "A",
            milestoneKind: .paperDeadline,
            roundComment: nil,
            targetDate: colNow.addingTimeInterval(10 * 86400),
            rawTimezone: "AoE",
            place: nil,
            dateRangeText: nil,
            link: "https://icml.cc",
            cfpLink: nil,
            publisher: nil,
            journalFirstNote: nil,
            cycleNote: nil,
            isExtended: false,
            stages: [],
            acceptanceHistory: [],
            openSpecialIssues: [],
            revisionTask: nil
        )
        let collidingPersonal = TrackedDisplayItem(
            id: "work-col-1",
            watchKey: "work:col-1",
            category: .personalRevision,
            abbr: "TPAMI",
            fullName: "Diffusive-KV",
            yearLabel: nil,
            domain: .AI,
            rank: .A,
            coreRank: nil,
            thcplRank: nil,
            milestoneKind: .personalRevision,
            roundComment: "大修返修中",
            targetDate: colNow.addingTimeInterval(12 * 86400),
            rawTimezone: "UTC+8",
            place: nil,
            dateRangeText: nil,
            link: "https://computer.org",
            cfpLink: nil,
            publisher: nil,
            journalFirstNote: nil,
            cycleNote: nil,
            isExtended: false,
            stages: [],
            acceptanceHistory: [],
            openSpecialIssues: [],
            revisionTask: nil
        )
        let sameWatchSibling = TrackedDisplayItem(
            id: "conf-AI-icml27-reb",
            watchKey: "conf:AI:ICML",
            category: .notificationAndRebuttal,
            abbr: "ICML",
            fullName: "ICML Rebuttal",
            yearLabel: "2027",
            domain: .AI,
            rank: .A,
            coreRank: nil,
            thcplRank: nil,
            milestoneKind: .rebuttalDeadline,
            roundComment: nil,
            targetDate: colNow.addingTimeInterval(11 * 86400),
            rawTimezone: "AoE",
            place: nil,
            dateRangeText: nil,
            link: "https://icml.cc",
            cfpLink: nil,
            publisher: nil,
            journalFirstNote: nil,
            cycleNote: nil,
            isExtended: false,
            stages: [],
            acceptanceHistory: [],
            openSpecialIssues: [],
            revisionTask: nil
        )
        let farFutureConf = TrackedDisplayItem(
            id: "conf-DB-vldb27",
            watchKey: "conf:DB:VLDB",
            category: .conferenceSubmission,
            abbr: "VLDB",
            fullName: "VLDB",
            yearLabel: "2027",
            domain: .DB,
            rank: .A,
            coreRank: nil,
            thcplRank: nil,
            milestoneKind: .paperDeadline,
            roundComment: nil,
            targetDate: colNow.addingTimeInterval(22 * 86400),
            rawTimezone: "AoE",
            place: nil,
            dateRangeText: nil,
            link: "https://vldb.org",
            cfpLink: nil,
            publisher: nil,
            journalFirstNote: nil,
            cycleNote: nil,
            isExtended: false,
            stages: [],
            acceptanceHistory: [],
            openSpecialIssues: [],
            revisionTask: nil
        )
        let detectedCollisions = WorkspaceBackupAndCollisionEngine.detectCollisions(
            for: inspectedTarget,
            candidates: [inspectedTarget, collidingPersonal, sameWatchSibling, farFutureConf],
            now: colNow
        )
        check(detectedCollisions.count == 1 && detectedCollisions[0].otherItemID == "work-col-1" && detectedCollisions[0].isPersonalWork,
              "Deadline Collision Radar detects +-5d crunch-week collision with personal work while ignoring same-watchKey & >5d items")

        // Isolated store tests for Undo Snapshot, Edit Work Metadata, Portable Backup Round-Trip, Keyboard Nav & Filter Reset
        let tmpStoreDir = FileManager.default.temporaryDirectory.appendingPathComponent("PaperPulseV25Test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmpStoreDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpStoreDir) }

        let isoService = CCFDataService(storageDirectory: tmpStoreDir)
        let isoStore = CCFDataStore(service: isoService, enableBackgroundNetworking: false)
        defer { isoStore.invalidateTimers() }

        let createdWork = isoStore.createResearchWork(
            title: "Original Draft Title",
            venueAbbr: "ASPLOS",
            domain: .DS,
            rank: .A,
            initialKind: .drafting,
            nextDeadline: colNow.addingTimeInterval(20 * 86400)
        )
        let newDDL = colNow.addingTimeInterval(35 * 86400)
        isoStore.updateResearchWorkMetadata(
            workID: createdWork.id,
            title: "Refined CXL-Memory Title",
            venueAbbr: "OSDI",
            domain: .DS,
            rank: .A,
            nextDeadline: newDDL
        )
        check(isoStore.researchWorks.first?.title == "Refined CXL-Memory Title" &&
              isoStore.researchWorks.first?.currentVenueAbbr == "OSDI" &&
              isoStore.researchWorks.first?.venueTrailSummary == "OSDI",
              "updateResearchWorkMetadata cleanly renames work title, venue, and single-step drafting trail without phantom transfer")

        isoStore.appendJourneyEvent(
            toWorkID: createdWork.id,
            kind: .majorRevision,
            venueAbbr: "TOCS",
            domain: .DS,
            rank: .A,
            reviewScores: "R1: Minor, R2: Major",
            note: "Add tail-latency evaluation"
        )
        let secondEvID = isoStore.researchWorks[0].latestEvent!.id
        isoStore.deleteJourneyEvent(workID: createdWork.id, eventID: secondEvID)
        check(isoStore.researchWorks[0].events.count == 1 && isoStore.canUndoDelete,
              "Deleting a journey event arms 6.5s Instant Undo Snapshot")
        let undoneEvent = isoStore.undoLastDelete()
        check(undoneEvent && isoStore.researchWorks[0].events.count == 2 && !isoStore.canUndoDelete,
              "undoLastDelete() restores deleted journey event losslessly")

        isoStore.deleteResearchWork(createdWork.id)
        check(isoStore.researchWorks.isEmpty && isoStore.canUndoDelete,
              "deleteResearchWork removes work and arms Instant Undo Snapshot")
        let undoneWork = isoStore.undoLastDelete()
        check(undoneWork && isoStore.researchWorks.count == 1 && isoStore.researchWorks[0].title == "Refined CXL-Memory Title",
              "undoLastDelete() restores deleted ResearchWorkProject with full multi-step history")

        isoStore.preferences.watchedVenueKeys.insert("conf:DS:OSDI")
        if let backupData = try? isoStore.exportPortableBackupData() {
            // Simulate cross-platform Windows PascalCase enum Kind ("MajorRevision") inside JSON
            let rawStr = String(data: backupData, encoding: .utf8)!.replacingOccurrences(of: "\"majorRevision\"", with: "\"MajorRevision\"")
            let crossPlatformData = rawStr.data(using: .utf8)!

            let targetDir = tmpStoreDir.appendingPathComponent("restored")
            let restoredStore = CCFDataStore(service: CCFDataService(storageDirectory: targetDir), enableBackgroundNetworking: false)
            defer { restoredStore.invalidateTimers() }
            let res = try? restoredStore.importPortableBackupData(crossPlatformData)
            check(res?.importedWorks == 1 &&
                  restoredStore.researchWorks.first?.events.count == 2 &&
                  restoredStore.researchWorks.first?.latestEvent?.kind == .majorRevision &&
                  restoredStore.preferences.watchedVenueKeys.contains("conf:DS:OSDI"),
                  "Portable Backup JSON exports & imports losslessly across macOS camelCase <-> Windows PascalCase schemas")
        } else {
            check(false, "exportPortableBackupData succeeded")
        }

        let firstNav = isoStore.moveKeyboardSelection(delta: 1)
        let secondNav = isoStore.moveKeyboardSelection(delta: 1)
        check(firstNav != nil && secondNav != nil && isoStore.pinnedItem?.id == secondNav?.id,
              "Keyboard navigation (↑/↓) steps cleanly across visible expanded items and updates pinnedItem")

        isoStore.searchText = "nonexistent-xyz-query"
        isoStore.focusOnlyDomain(.CG)
        isoStore.recomputeAll()
        check(isoStore.hasCustomFilterOrSearch, "hasCustomFilterOrSearch detects narrow search/domain subset")
        isoStore.resetAllFiltersAndSearch()
        check(!isoStore.hasCustomFilterOrSearch && isoStore.preferences.enabledDomains.count == 10 && isoStore.preferences.enabledRanks.count == 3,
              "resetAllFiltersAndSearch restores empty search, all 10 CCF domains, and all 3 CCF tiers in 1 click")

        // 17. V2.5 Adversarial Audit Regression Tests: Strict Calendar Date Bounds, QuickCommand Stage Defaults, Relay SI/Journal Dedup, Sanitized Backup Import, Rank Solo-Focus, Privacy Shield Toasts & Sprint Undo Restore
        check(DeadlineTimeEngine.parseDeadlineDate("2027-02-29", timezone: "AoE") == nil &&
              DeadlineTimeEngine.parseDeadlineDate("2027-04-31 23:59:59", timezone: "UTC") == nil &&
              DeadlineTimeEngine.parseDeadlineDate("2028-02-29", timezone: "UTC") != nil,
              "DeadlineTimeEngine rejects non-existent calendar dates (2027-02-29, 2027-04-31) without silent rollover while accepting leap-year 2028-02-29")

        if let singleDigitDate = DeadlineTimeEngine.parseDeadlineDate("2027-5-1", timezone: "UTC+8"),
           let bjTZ = TimeZone(secondsFromGMT: 8 * 3600) {
            let fmt = DeadlineTimeEngine.formatLocalDeadline(singleDigitDate, localTimeZone: bjTZ)
            check(fmt == "2027-05-01 23:59", "Single-digit month/day date-only string '2027-5-1' parses cleanly to 2027-05-01 23:59 (got \(fmt))")
        } else {
            check(false, "Single-digit month/day date-only string '2027-5-1' parsed non-nil")
        }

        let cmdR1Default = QuickCommandParser.parse("+ tpami r1", venueCatalog: catalog, now: now)
        let cmdR2Default = QuickCommandParser.parse("+ tpami r2", venueCatalog: catalog, now: now)
        let cmdSingleDigitAbs = QuickCommandParser.parse("+ tpami r1 2027-5-1", venueCatalog: catalog, now: now)
        if let d1 = cmdR1Default?.deadline, let d2 = cmdR2Default?.deadline {
            let r1Days = Int(round(d1.timeIntervalSince(now) / 86400.0))
            let r2Days = Int(round(d2.timeIntervalSince(now) / 86400.0))
            check((44...46).contains(r1Days) && (20...22).contains(r2Days) && cmdSingleDigitAbs?.note.isEmpty == true,
                  "QuickCommandParser uses stage-aware follow-up defaults (R1 ~45d, R2 ~21d) and parses '2027-5-1' as deadline rather than note")
        } else {
            check(false, "QuickCommandParser stage-aware default commands parsed")
        }

        if let cvprNotif = aiResolved.notifications.first {
            let tpamiSI = TrackedDisplayItem(
                id: "si-tpami-1",
                watchKey: "si:tpami-1",
                category: .specialIssueAndJF,
                abbr: "TPAMI",
                fullName: "TPAMI Special Issue on Multimodal Reasoning",
                yearLabel: nil,
                domain: .AI,
                rank: .A,
                coreRank: nil,
                thcplRank: nil,
                milestoneKind: .specialIssue,
                roundComment: nil,
                targetDate: DeadlineTimeEngine.parseDeadlineDate("2027-03-25 23:59:59", timezone: "AoE"),
                rawTimezone: "AoE",
                place: nil,
                dateRangeText: nil,
                link: "https://computer.org",
                cfpLink: nil,
                publisher: "IEEE",
                journalFirstNote: nil,
                cycleNote: nil,
                isExtended: false,
                stages: [],
                acceptanceHistory: [],
                openSpecialIssues: [],
                revisionTask: nil
            )
            let tpamiRolling = TrackedDisplayItem(
                id: "j-tpami",
                watchKey: "journal:TPAMI",
                category: .coreJournal,
                abbr: "TPAMI",
                fullName: "TPAMI",
                yearLabel: nil,
                domain: .AI,
                rank: .A,
                coreRank: nil,
                thcplRank: nil,
                milestoneKind: .rollingJournal,
                roundComment: nil,
                targetDate: nil,
                rawTimezone: nil,
                place: nil,
                dateRangeText: nil,
                link: "https://computer.org",
                cfpLink: nil,
                publisher: "IEEE",
                journalFirstNote: nil,
                cycleNote: nil,
                isExtended: false,
                stages: [],
                acceptanceHistory: [],
                openSpecialIssues: [],
                revisionTask: nil
            )
            let ijcvRolling = TrackedDisplayItem(
                id: "j-ijcv",
                watchKey: "journal:IJCV",
                category: .coreJournal,
                abbr: "IJCV",
                fullName: "IJCV",
                yearLabel: nil,
                domain: .AI,
                rank: .A,
                coreRank: nil,
                thcplRank: nil,
                milestoneKind: .rollingJournal,
                roundComment: nil,
                targetDate: nil,
                rawTimezone: nil,
                place: nil,
                dateRangeText: nil,
                link: "https://springer.com",
                cfpLink: nil,
                publisher: "Springer",
                journalFirstNote: nil,
                cycleNote: nil,
                isExtended: false,
                stages: [],
                acceptanceHistory: [],
                openSpecialIssues: [],
                revisionTask: nil
            )
            let dedupRelay = ResubmissionRelayEngine.recommendRelayTargets(
                for: cvprNotif,
                conferencePool: [],
                specialIssuePool: [tpamiSI],
                journalPool: [tpamiRolling, ijcvRolling]
            )
            let tpamiCount = dedupRelay.relays.filter { $0.abbr == "TPAMI" }.count
            let hasIJCV = dedupRelay.relays.contains { $0.abbr == "IJCV" }
            check(tpamiCount == 1 && hasIJCV,
                  "ResubmissionRelayEngine deduplicates rolling journal against open Special Issue of same venue (TPAMI x1 + fallback IJCV)")
        }

        // Malformed backup JSON sanitization (blank work ID, duplicate event IDs, out-of-range/duplicate reminderLeadDays)
        let dirtyBackupJSON = """
        {
          "schemaVersion": 1,
          "exportedAtISO": "2026-12-22T12:00:00Z",
          "platform": "Windows",
          "watchedVenueKeys": ["", "conf:AI:NeurIPS"],
          "enabledDomains": ["ai"],
          "enabledRanks": ["a"],
          "reminderLeadDays": [-3, 0, 7, 7, 14, 999],
          "researchWorks": [
            {
              "id": "   ",
              "title": "Imported Dirty Work",
              "currentVenueAbbr": "NeurIPS",
              "domain": "AI",
              "currentRank": "A",
              "createdAtISO": "2026-12-01T00:00:00Z",
              "isArchived": false,
              "events": [
                { "id": "dup-ev", "kind": "Submitted", "timestampISO": "2026-12-01T00:00:00Z", "venueAbbr": "NeurIPS", "rank": "A", "note": "e1" },
                { "id": "dup-ev", "kind": "MajorRevision", "timestampISO": "2026-12-10T00:00:00Z", "venueAbbr": "NeurIPS", "rank": "A", "note": "e2" }
              ]
            }
          ]
        }
        """.data(using: .utf8)!
        if let sanitized = try? WorkspaceBackupAndCollisionEngine.importBackupJSON(
            data: dirtyBackupJSON,
            existingPreferences: UserPreferences(),
            existingWorks: []
        ) {
            let evIDs = Set(sanitized.mergedWorks.first?.events.map(\.id) ?? [])
            check(sanitized.mergedPreferences.reminderLeadDays == [14, 7] &&
                  sanitized.mergedWorks.count == 1 &&
                  !(sanitized.mergedWorks[0].id.trimmingCharacters(in: .whitespaces).isEmpty) &&
                  evIDs.count == 2,
                  "WorkspaceBackupAndCollisionEngine sanitizes blank work IDs, duplicate event IDs, and out-of-range reminderLeadDays")
        } else {
            check(false, "WorkspaceBackupAndCollisionEngine imported dirty backup JSON safely")
        }

        // toggleRankFilter solo-focus parity + Privacy Shield toast masking + ActiveSprint undo restoration
        isoStore.selectAllRanks()
        isoStore.toggleRankFilter(.A)
        check(isoStore.preferences.enabledRanks == [.A],
              "toggleRankFilter(.A) from all 3 tiers solo-focuses CCF-A identically to Windows ToggleRankFilter")
        isoStore.selectAllRanks()

        isoStore.preferences.presentationPrivacyMode = true
        let secretTitle = "Confidential Zero-Day Kernel Exploit Manuscript"
        let secretWork = isoStore.createResearchWork(
            title: secretTitle,
            venueAbbr: "CCS",
            domain: .SC,
            rank: .A,
            initialKind: .submitted,
            nextDeadline: colNow.addingTimeInterval(15 * 86400)
        )
        let createToastMasked = !(isoStore.toastMessage?.contains(secretTitle) ?? true) && (isoStore.toastMessage?.contains("在投稿件") ?? false)
        isoStore.appendJourneyEvent(toWorkID: secretWork.id, kind: .accepted, venueAbbr: "CCS", rank: .A)
        let acceptToastMasked = !(isoStore.toastMessage?.contains(secretTitle) ?? true) && (isoStore.toastMessage?.contains("在投稿件") ?? false)
        isoStore.toggleWorkArchived(secretWork.id)
        let archiveToastMasked = !(isoStore.toastMessage?.contains(secretTitle) ?? true) && (isoStore.toastMessage?.contains("在投稿件") ?? false)
        isoStore.toggleWorkArchived(secretWork.id) // unarchive back to active

        if let secretItem = isoStore.personalRevisionItems.first(where: { $0.workProject?.id == secretWork.id }),
           let firstChecklistID = SprintChecklistItem.defaultConferenceChecklist.first?.id {
            isoStore.toggleActiveSprint(for: secretItem)
            isoStore.toggleSprintChecklistItem(firstChecklistID)
            check(isoStore.activeSprint?.completedCount == 1, "ActiveSprint armed with 1 completed checklist item on personal work")

            isoStore.deleteResearchWork(secretWork.id)
            let deleteToastMasked = !(isoStore.toastMessage?.contains(secretTitle) ?? true) && (isoStore.toastMessage?.contains("在投稿件") ?? false)
            check(createToastMasked && acceptToastMasked && archiveToastMasked && deleteToastMasked,
                  "Privacy Shield masks sensitive manuscript titles across create, accept, archive, and delete Toast banners")
            check(isoStore.activeSprint == nil, "Deleting sprinting personal work clears activeSprint")

            let restoredWithSprint = isoStore.undoLastDelete()
            check(restoredWithSprint && isoStore.activeSprint?.completedCount == 1 && isoStore.activeSprintItem?.workProject?.id == secretWork.id,
                  "undoLastDelete() losslessly restores ActiveSprint configuration & checklist progress alongside deleted work")
        } else {
            check(false, "Resolved personal work display item for sprint & privacy toast test")
        }
        isoStore.preferences.presentationPrivacyMode = false

        // 17. Launch-at-Login Per-User LaunchAgent Management, CJK/Space Path Safety & Relocation Self-Healing (100% Isolated Temp Dir)
        let launchTempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("paperpulse-launchagent-test-\(UUID().uuidString)", isDirectory: true)
        let launchStoreDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("paperpulse-launchstore-test-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: launchTempDir)
            try? FileManager.default.removeItem(at: launchStoreDir)
        }

        let rejectedRunnerPath = LaunchAtLoginService.resolveDefaultAppOrExecutablePath(
            bundleURL: URL(fileURLWithPath: "/tmp/.build/debug"),
            executableURL: URL(fileURLWithPath: "/tmp/.build/debug/PaperPulseTestRunner")
        )
        let extractedBundlePath = LaunchAtLoginService.resolveDefaultAppOrExecutablePath(
            bundleURL: URL(fileURLWithPath: "/Users/scholar/Downloads"),
            executableURL: URL(fileURLWithPath: "/Users/scholar/Downloads/PaperPulse.app/Contents/MacOS/PaperPulse")
        )
        check(rejectedRunnerPath == nil && extractedBundlePath == "/Users/scholar/Downloads/PaperPulse.app",
              "LaunchAtLoginService blocks test-runner binaries and resolves enclosing PaperPulse.app bundle path")

        let initialAppPath = "/Users/scholar/我的科研工具 My Tools/PaperPulse.app"
        let launchSvc1 = LaunchAtLoginService(
            launchAgentsDirectory: launchTempDir,
            targetPathResolver: { initialAppPath }
        )
        let launchStore = CCFDataStore(
            service: CCFDataService(storageDirectory: launchStoreDir),
            launchAtLoginService: launchSvc1,
            enableBackgroundNetworking: false
        )
        let enabledOK = launchStore.setLaunchAtLogin(true)
        check(enabledOK &&
              launchStore.preferences.launchAtLogin &&
              launchSvc1.isCurrentlyRegistered() &&
              launchSvc1.registeredTargetPath() == initialAppPath &&
              FileManager.default.fileExists(atPath: launchSvc1.plistURL.path),
              "setLaunchAtLogin(true) writes valid per-user LaunchAgent plist preserving spaces & CJK bundle paths")

        let relocatedAppPath = "/Applications/PaperPulse.app"
        let launchSvcMoved = LaunchAtLoginService(
            launchAgentsDirectory: launchTempDir,
            targetPathResolver: { relocatedAppPath }
        )
        let launchStoreMoved = CCFDataStore(
            service: CCFDataService(storageDirectory: launchStoreDir),
            launchAtLoginService: launchSvcMoved,
            enableBackgroundNetworking: false
        )
        launchStoreMoved.reconcileLaunchAtLoginOnStartup()
        check(launchStoreMoved.preferences.launchAtLogin &&
              launchSvcMoved.registeredTargetPath() == relocatedAppPath,
              "reconcileLaunchAtLoginOnStartup() self-heals LaunchAgent plist target path when PaperPulse.app moves to /Applications")

        let disabledOK = launchStoreMoved.setLaunchAtLogin(false)
        check(disabledOK &&
              !launchStoreMoved.preferences.launchAtLogin &&
              !launchSvcMoved.isCurrentlyRegistered() &&
              !FileManager.default.fileExists(atPath: launchSvcMoved.plistURL.path),
              "setLaunchAtLogin(false) removes LaunchAgent plist cleanly and persists disabled state")

        let legacyPrefData = #"{"windowPinMode":"alwaysOnTop","glassDarkness":0.42}"#.data(using: .utf8)!
        let decodedLegacyPref = try? JSONDecoder().decode(UserPreferences.self, from: legacyPrefData)
        check(decodedLegacyPref?.launchAtLogin == false,
              "Legacy user_preferences.json without launchAtLogin key decodes cleanly with launchAtLogin == false")

        // 18. Anti-Jitter Row-2 -> Row-1 Hover Handoff & In-Place Detail Card Transition Policy
        let coldOpenDecision = HoverTransitionPolicy.decideDetailChoreography(
            previousChoreographedItemID: nil,
            newItemID: "conf-row-2",
            wasDetailCardVisible: false,
            dynamicEffectsEnabled: true
        )
        let row2ToRow1Decision = HoverTransitionPolicy.decideDetailChoreography(
            previousChoreographedItemID: "conf-row-2",
            newItemID: "conf-row-1",
            wasDetailCardVisible: true,
            dynamicEffectsEnabled: true
        )
        check(coldOpenDecision.shouldPlayFullCardEntrance && !coldOpenDecision.shouldGlideChartInPlace &&
              !row2ToRow1Decision.shouldPlayFullCardEntrance && row2ToRow1Decision.shouldGlideChartInPlace,
              "Detail Card plays 3-stage entrance only from closed state and stays rock-steady in-place when sliding Row 2 -> Row 1")

        check(!HoverTransitionPolicy.shouldClearHoveredKeyAfterGrace(currentHoveredKey: "conferences-row1", exitedKey: "conferences-row2") &&
              HoverTransitionPolicy.shouldClearHoveredKeyAfterGrace(currentHoveredKey: "conferences-row2", exitedKey: "conferences-row2"),
              "Row-2 exit grace timer cancels cleanly once Row-1 claims hover without intermediate nil flicker")

        check(!HoverTransitionPolicy.shouldDismissTransientDetail(hasPinnedItem: false, currentHoveredRowID: "conferences-row1", isCursorInsideDetailCard: false) &&
              HoverTransitionPolicy.shouldDismissTransientDetail(hasPinnedItem: false, currentHoveredRowID: nil, isCursorInsideDetailCard: false),
              "Delayed Detail Card exit timer never clears hoveredItem while cursor is hovering a sidebar row")

        print("=== Summary: \(passed) passed, \(failed) failed ===")
        if failed > 0 {
            exit(1)
        }
    }
}
