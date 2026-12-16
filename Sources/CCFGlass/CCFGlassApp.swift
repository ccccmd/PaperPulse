import AppKit
import SwiftUI
import CCFGlassCore

@MainActor
final class CCFGlassAppDelegate: NSObject, NSApplicationDelegate {
    private var store: CCFDataStore!
    private var interactionState: PanelInteractionState!
    private var panel: FloatingGlassPanel!
    private var statusBar: StatusBarController!
    private var hotKeyController: GlobalHotKeyController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        store = CCFDataStore()
        interactionState = PanelInteractionState()
        panel = FloatingGlassPanel()
        interactionState.panel = panel
        interactionState.store = store
        panel.interactionState = interactionState
        interactionState.restoreSavedPositionOnLaunch()

        applyLaunchArgumentsIfPresent()

        let rootView = RootDesktopGlassCanvasView(
            store: store,
            interactionState: interactionState
        )
        let hostingView = PassthroughHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: FloatingGlassPanel.canvasSize)
        hostingView.interactionState = interactionState

        panel.contentView = hostingView
        panel.applyPinMode(store.preferences.windowPinMode)

        if store.preferences.windowPinMode != .hotkeyOverlay {
            panel.orderFrontRegardless()
        }

        statusBar = StatusBarController(
            store: store,
            interactionState: interactionState,
            panel: panel
        )
        hotKeyController = GlobalHotKeyController { [weak self] in
            self?.interactionState.toggleVisibilityFromShortcutOrMenuBar()
        }

        if CommandLine.arguments.contains("--verify-window-mechanics") {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 350_000_000)
                let ok = self.runWindowMechanicsSelfTest()
                exit(ok ? 0 : 1)
            }
            return
        }

        if let snapArg = CommandLine.arguments.first(where: { $0.hasPrefix("--render-snapshots=") }) {
            let outDir = String(snapArg.dropFirst("--render-snapshots=".count))
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 600_000_000)
                await self.exportVerificationSnapshots(to: URL(fileURLWithPath: outDir))
                NSApp.terminate(nil)
            }
        }
    }

    private func applyLaunchArgumentsIfPresent() {
        let args = CommandLine.arguments
        if args.contains("--state-collapsed") {
            store.isExpanded = false
        } else if args.contains("--state-expanded") {
            store.isExpanded = true
            store.expandedSections = [.overview, .notifications]
            store.pinnedItem = nil
        } else if let detailArg = args.first(where: { $0.hasPrefix("--state-detail=") }) {
            let abbr = String(detailArg.dropFirst("--state-detail=".count)).uppercased()
            store.isExpanded = true
            store.expandedSections = [.overview, .notifications, .conferences]
            let pool = store.conferenceItems + store.notificationItems + store.overviewItems + store.coreJournalItems
            if let match = pool.first(where: { $0.abbr.uppercased() == abbr && !$0.acceptanceHistory.isEmpty })
                ?? pool.first(where: { $0.abbr.uppercased() == abbr })
                ?? store.conferenceItems.first(where: { !$0.acceptanceHistory.isEmpty }) {
                store.pinnedItem = match
            }
        }
    }

    /// Renders 2x Retina verification snapshots of all V2 interactive glass states over a warm dark-desk studio backdrop
    private func exportVerificationSnapshots(to directory: URL) async {
        GlassTheme.useInWindowPreviewMaterial = true
        let originalSprint = store.activeSprint
        let originalDomains = store.preferences.enabledDomains
        let originalRanks = store.preferences.enabledRanks
        let originalWorks = store.researchWorks
        defer {
            store.searchText = ""
            store.isShowingDomainPopover = false
            store.isShowingSettings = false
            store.isShowingAddRevision = false
            store.preferences.enabledDomains = originalDomains
            store.preferences.enabledRanks = originalRanks
            store.researchWorks = originalWorks
            store.activeSprint = originalSprint
            GlassTheme.useInWindowPreviewMaterial = false
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        // State 1: Collapsed Floating Glass Rail
        store.isExpanded = false
        store.pinnedItem = nil
        interactionState.hoveredRailKey = "ring"
        try? await Task.sleep(nanoseconds: 200_000_000)
        renderSnapshot(named: "v2_1_collapsed_ring_rail.png", in: directory)

        // State 2: Expanded Sidebar with Quick Command Preview + Active Sprint Cabin HUD
        interactionState.hoveredRailKey = nil
        store.isExpanded = true
        store.expandedSections = [.overview]
        store.pinnedItem = nil
        store.hoveredItem = nil
        if let issta = store.conferenceItems.first(where: { $0.abbr == "ISSTA" }) {
            var demoChecklist = SprintChecklistItem.defaultConferenceChecklist
            demoChecklist[0].isDone = true
            demoChecklist[1].isDone = true
            store.activeSprint = ActiveSprintConfig(
                targetWatchKey: issta.watchKey,
                targetDisplayTitle: "ISSTA 2027",
                checklist: demoChecklist
            )
        }
        store.searchText = "+ tosem r1 45d"
        interactionState.hoveredRowID = "sec-overview"
        try? await Task.sleep(nanoseconds: 200_000_000)
        renderSnapshot(named: "v2_2_sprint_and_command.png", in: directory)

        // State 3: Expanded Sidebar + Floating Detail Card with Plan B Relay
        store.searchText = ""
        store.activeSprint = originalSprint
        store.expandedSections = [.overview, .notifications]
        let icseRelayCandidate = store.notificationItems.first(where: { $0.abbr == "ICSE" && !$0.acceptanceHistory.isEmpty })
            ?? store.conferenceItems.first(where: { $0.abbr == "ISSTA" && !$0.acceptanceHistory.isEmpty })
        store.pinnedItem = icseRelayCandidate
        if let rc = icseRelayCandidate {
            interactionState.hoveredRowID = "overview-\(rc.id)"
            interactionState.hoveredRowHorizonDays = 3.0
        }
        try? await Task.sleep(nanoseconds: 200_000_000)
        renderSnapshot(named: "v2_3_relay_detail_card.png", in: directory)

        // State 4: Clipboard Share Card
        if let shareTarget = icseRelayCandidate {
            ShareCardRenderer.copyShareCardToClipboard(
                item: shareTarget,
                store: store,
                interactionState: interactionState
            )
            if let clipPNG = NSPasteboard.general.data(forType: .png) {
                try? clipPNG.write(to: directory.appendingPathComponent("v2_4_clipboard_share_card.png"), options: .atomic)
            }
        }

        // Stress Test 1: Exact reproduction of user's screenshot (1 domain selected + domain drawer open + 5-button watched+sprinting detail card!)
        store.toastMessage = nil
        store.preferences.enabledDomains = [.SE]
        store.isShowingDomainPopover = true
        if let issta = store.conferenceItems.first(where: { $0.abbr == "ISSTA" }) {
            store.activeSprint = ActiveSprintConfig(targetWatchKey: issta.watchKey, targetDisplayTitle: "ISSTA 2027")
            store.pinnedItem = issta
        }
        try? await Task.sleep(nanoseconds: 200_000_000)
        renderSnapshot(named: "stress_1_domain_drawer_single_se.png", in: directory)

        // Stress Test 2: Settings Overlay (3 edge-snap buttons + 5 reminder day pills)
        store.isShowingDomainPopover = false
        store.isShowingSettings = true
        try? await Task.sleep(nanoseconds: 200_000_000)
        renderSnapshot(named: "stress_2_settings_overlay.png", in: directory)

        // State 5: Research Work & Multi-Venue Submission Journey Timeline Card
        store.isShowingSettings = false
        store.preferences.enabledDomains = Set(CCFDomain.allCases)
        let now = Date()
        let demoWork = ResearchWorkProject(
            title: "LLM4FL: 基于大模型的缺陷定位",
            currentVenueAbbr: "TOSEM",
            domain: .SE,
            currentRank: .A,
            nextDeadline: now.addingTimeInterval(28 * 86400 + 5 * 3600),
            createdAt: now.addingTimeInterval(-125 * 86400),
            events: [
                SubmissionJourneyEvent(
                    kind: .submitted,
                    timestamp: now.addingTimeInterval(-120 * 86400),
                    venueAbbr: "ICSE",
                    rank: .A,
                    manuscriptID: "#1402",
                    note: "ICSE Research Track 初稿投递"
                ),
                SubmissionJourneyEvent(
                    kind: .rebuttalSubmitted,
                    timestamp: now.addingTimeInterval(-72 * 86400),
                    venueAbbr: "ICSE",
                    rank: .A,
                    reviewScores: "WA / WR / R",
                    note: "提交 800 词 Rebuttal 回应真实缺陷泛化性问题"
                ),
                SubmissionJourneyEvent(
                    kind: .rejected,
                    timestamp: now.addingTimeInterval(-50 * 86400),
                    venueAbbr: "ICSE",
                    rank: .A,
                    reviewScores: "WA / WR / R",
                    note: "未录用；吸收 R2 建议扩充 Defects4J V2 实验后转投顶刊"
                ),
                SubmissionJourneyEvent(
                    kind: .submitted,
                    timestamp: now.addingTimeInterval(-32 * 86400),
                    venueAbbr: "TOSEM",
                    rank: .A,
                    manuscriptID: "TOSEM-26-0418",
                    note: "扩充 18 页实验正式转投 ACM TOSEM"
                ),
                SubmissionJourneyEvent(
                    kind: .majorRevision,
                    timestamp: now.addingTimeInterval(-2 * 86400),
                    venueAbbr: "TOSEM",
                    rank: .A,
                    reviewScores: "Major / Minor / Minor",
                    note: "一审返回大修，三位审稿人评价正面，需在 30 天内补统计显著性检验"
                )
            ]
        )
        store.researchWorks = [demoWork]
        store.expandedSections = [.revisions, .overview]
        store.activeSection = .revisions
        store.pinnedItem = store.personalRevisionItems.first
        try? await Task.sleep(nanoseconds: 220_000_000)
        renderSnapshot(named: "v2_5_paper_journey_timeline.png", in: directory)
    }

    private func renderSnapshot(named fileName: String, in directory: URL) {
        let previewSize = NSSize(width: 716, height: 706)
        let previewScene = ZStack(alignment: .topLeading) {
            // Warm lamp-lit dark wooden desk ambient backdrop (demonstrating frosted glass layering)
            LinearGradient(
                colors: [
                    Color(red: 0.16, green: 0.10, blue: 0.06),
                    Color(red: 0.09, green: 0.065, blue: 0.05),
                    Color(red: 0.04, green: 0.04, blue: 0.05)
                ],
                startPoint: .topTrailing,
                endPoint: .bottomLeading
            )
            RadialGradient(
                colors: [
                    Color(red: 0.96, green: 0.66, blue: 0.34).opacity(0.42),
                    Color(red: 0.62, green: 0.36, blue: 0.16).opacity(0.18),
                    Color.clear
                ],
                center: UnitPoint(x: 0.68, y: 0.22),
                startRadius: 20,
                endRadius: 430
            )
            RadialGradient(
                colors: [
                    Color(red: 0.76, green: 0.52, blue: 0.28).opacity(0.20),
                    Color.clear
                ],
                center: UnitPoint(x: 0.25, y: 0.45),
                startRadius: 10,
                endRadius: 300
            )

            RootDesktopGlassCanvasView(
                store: store,
                interactionState: interactionState
            )
            .padding(.leading, 18)
            .padding(.top, 8)
        }
        .frame(width: previewSize.width, height: previewSize.height)
        .environment(\.colorScheme, .dark)

        let snapWindow = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: previewSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        snapWindow.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: previewScene)
        host.frame = NSRect(origin: .zero, size: previewSize)
        snapWindow.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))

        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: directory.appendingPathComponent(fileName), options: .atomic)
            }
        }
        snapWindow.orderOut(nil)
    }

    /// Automated end-to-end verification of window move, center-cross flip compensation, left/right magnetic snap, edge tuck, and hide/restore
    private func runWindowMechanicsSelfTest() -> Bool {
        guard let screen = panel.screen ?? NSScreen.main else { return false }
        let vis = screen.visibleFrame
        var allPassed = true

        func verify(_ cond: Bool, _ msg: String) {
            if cond {
                print("  ✓ [WINDOW PASS] \(msg)")
            } else {
                print("  ✗ [WINDOW FAIL] \(msg)")
                allPassed = false
            }
        }

        // 1. Free drag across screen center (zero-jump flip check)
        store.isExpanded = true
        interactionState.snapToEdge(.left, animated: false, showFeedback: false)
        var anchor = panel.frame.origin
        let startRange = interactionState.mainIslandScreenRangeX(forWindowMinX: anchor.x)
        let deltaRight = vis.width * 0.62
        interactionState.dragWindow(
            toProposedOrigin: NSPoint(x: anchor.x + deltaRight, y: anchor.y),
            adjustAnchorOrigin: &anchor
        )
        let movedRange = interactionState.mainIslandScreenRangeX(forWindowMinX: panel.frame.minX)
        let expectedMinX = startRange.minX + deltaRight
        verify(interactionState.flipDetailToLeft == true, "Dragging past screen center flips detail card to left side")
        verify(abs(movedRange.minX - expectedMinX) < 1.5, "Zero visual pixel jump across center flip (expected \(expectedMinX), got \(movedRange.minX))")

        // 2. Right-edge magnetic snap
        interactionState.snapToEdge(.right, animated: false, showFeedback: false)
        let rightRange = interactionState.mainIslandScreenRangeX(forWindowMinX: panel.frame.minX)
        verify(abs(rightRange.maxX - (vis.maxX - PanelInteractionState.dockedEdgeGap)) < 1.0,
               "Right-edge snap aligns island maxX flush to screen right edge - 6pt")

        // 3. Left-edge magnetic snap
        interactionState.snapToEdge(.left, animated: false, showFeedback: false)
        let leftRange = interactionState.mainIslandScreenRangeX(forWindowMinX: panel.frame.minX)
        verify(abs(leftRange.minX - (vis.minX + PanelInteractionState.dockedEdgeGap)) < 1.0,
               "Left-edge snap aligns island minX flush to screen left edge + 6pt")

        // 4. Edge tuck & untuck
        interactionState.tuckToDockedEdge(side: .left)
        verify(interactionState.isEdgeTucked == true, "Tuck to left edge activates EdgePeekHandleView")
        interactionState.untuckFromEdge(fromHover: false)
        verify(interactionState.isEdgeTucked == false, "Untuck restores glass sidebar cleanly")

        // 5. Hide completely to Menu Bar & restore via shortcut/status bar toggle
        interactionState.hideCompletelyToMenuBar()
        verify(panel.isVisible == false, "Hide button orders floating panel off-screen")
        interactionState.toggleVisibilityFromShortcutOrMenuBar()
        verify(panel.isVisible == true, "Shortcut / Menu Bar toggle restores hidden panel onto screen")

        return allPassed
    }
}

@main
struct CCFGlassMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = MainActor.assumeIsolated { CCFGlassAppDelegate() }
        app.delegate = delegate
        app.run()
    }
}
