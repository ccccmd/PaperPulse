import AppKit
import SwiftUI
import PaperPulseCore

@MainActor
final class PaperPulseAppDelegate: NSObject, NSApplicationDelegate {
    private var store: CCFDataStore!
    private var interactionState: PanelInteractionState!
    private var panel: FloatingGlassPanel!
    private var statusBar: StatusBarController!
    private var hotKeyController: GlobalHotKeyController!
    private var cliTempStorageDir: URL?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        installStandardEditMenu()

        let isCLIDiagnosticMode = CommandLine.arguments.contains("--verify-window-mechanics")
            || CommandLine.arguments.contains(where: { $0.hasPrefix("--render-snapshots=") })

        if isCLIDiagnosticMode {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("paperpulse-cli-\(UUID().uuidString)", isDirectory: true)
            cliTempStorageDir = tmp
            store = CCFDataStore(service: CCFDataService(storageDirectory: tmp), enableBackgroundNetworking: false)
        } else {
            store = CCFDataStore()
            store.reconcileLaunchAtLoginOnStartup()
        }

        interactionState = PanelInteractionState()
        interactionState.disableWindowStatePersistence = isCLIDiagnosticMode
        panel = FloatingGlassPanel()
        interactionState.panel = panel
        interactionState.store = store
        panel.interactionState = interactionState
        if !isCLIDiagnosticMode {
            interactionState.restoreSavedPositionOnLaunch()
        }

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

        if !isCLIDiagnosticMode && store.preferences.windowPinMode != .hotkeyOverlay {
            panel.orderFrontRegardless()
        }

        statusBar = StatusBarController(
            store: store,
            interactionState: interactionState,
            panel: panel
        )
        if !isCLIDiagnosticMode {
            hotKeyController = GlobalHotKeyController { [weak self] in
                let activeScreen = PanelInteractionState.resolveScreen(forGlobalPoint: NSEvent.mouseLocation)
                self?.interactionState.toggleVisibilityFromShortcutOrMenuBar(onScreen: activeScreen)
            }
        }

        if CommandLine.arguments.contains("--verify-window-mechanics") {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 250_000_000)
                let ok = self.runWindowMechanicsSelfTest()
                self.cleanupCLITempDir()
                exit(ok ? 0 : 1)
            }
            return
        }

        if let snapArg = CommandLine.arguments.first(where: { $0.hasPrefix("--render-snapshots=") }) {
            let outDir = String(snapArg.dropFirst("--render-snapshots=".count))
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 450_000_000)
                await self.exportVerificationSnapshots(to: URL(fileURLWithPath: outDir))
                self.cleanupCLITempDir()
                NSApp.terminate(nil)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        let activeScreen = PanelInteractionState.resolveScreen(forGlobalPoint: NSEvent.mouseLocation)
        interactionState?.showPanelFromMenuBarOrHotkey(onScreen: activeScreen)
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        store?.invalidateTimers()
        interactionState?.invalidateTimers()
        cleanupCLITempDir()
    }

    private func cleanupCLITempDir() {
        if let tmp = cliTempStorageDir {
            try? FileManager.default.removeItem(at: tmp)
            cliTempStorageDir = nil
        }
    }

    /// 为 LSUIElement / .accessory 模式注册标准 Edit 快捷键菜单，确保搜索框与表单内 ⌘A / ⌘C / ⌘V / ⌘X / ⌘Z 原生可用
    private func installStandardEditMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出 PaperPulse", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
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

    /// Renders 2x Retina verification snapshots across all 10 CS domains over a warm studio backdrop
    private func exportVerificationSnapshots(to directory: URL) async {
        interactionState.disableDetailAnimationForSnapshots = true
        defer {
            interactionState.disableDetailAnimationForSnapshots = false
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        // Add a representative multi-domain watchlist for realistic overview preview (AI + DB + DS + SC)
        store.preferences.watchedVenueKeys = [
            "conf:AI:CVPR", "conf:AI:ACL", "conf:DB:VLDB", "conf:SC:CCS", "journal:TPAMI"
        ]
        store.recomputeAll()

        // State 1: Collapsed Floating Glass Rail
        store.isExpanded = false
        store.pinnedItem = nil
        interactionState.hoveredRailKey = "ring"
        try? await Task.sleep(nanoseconds: 180_000_000)
        renderSnapshot(named: "v2_1_collapsed_ring_rail.png", in: directory)

        // State 2: Expanded Sidebar with Quick Command Preview + Active Sprint Cabin HUD (Pan-CS)
        interactionState.hoveredRailKey = nil
        store.isExpanded = true
        store.expandedSections = [.overview]
        store.pinnedItem = nil
        store.hoveredItem = nil
        if let sprintCandidate = store.conferenceItems.first(where: { $0.abbr == "ACL" })
            ?? store.conferenceItems.first(where: { $0.rank == .A }) {
            var demoChecklist = SprintChecklistItem.defaultConferenceChecklist
            demoChecklist[0].isDone = true
            demoChecklist[1].isDone = true
            store.activeSprint = ActiveSprintConfig(
                targetWatchKey: sprintCandidate.watchKey,
                targetItemID: sprintCandidate.id,
                targetDisplayTitle: "\(sprintCandidate.abbr) \(sprintCandidate.yearLabel ?? "")",
                checklist: demoChecklist
            )
        }
        store.searchText = "+ tpami r1 45d"
        interactionState.hoveredRowID = "sec-overview"
        try? await Task.sleep(nanoseconds: 180_000_000)
        renderSnapshot(named: "v2_2_sprint_and_command.png", in: directory)

        // State 3: Expanded Sidebar + Floating Detail Card with 5-Year Sparkline & Plan B Relay
        store.searchText = ""
        store.activeSprint = nil
        store.recomputeAll()
        store.expandedSections = [.overview, .notifications]
        let relayCandidate = (store.notificationItems + store.conferenceItems).first(where: { item in
            item.rank == .A &&
            !item.acceptanceHistory.isEmpty &&
            !store.relayRecommendations(for: item).relays.isEmpty &&
            (item.abbr == "CVPR" || item.abbr == "ACL" || item.abbr == "CCS" || item.abbr == "SIGMOD" || item.abbr == "VLDB")
        }) ?? (store.notificationItems + store.conferenceItems).first(where: {
            !$0.acceptanceHistory.isEmpty && !store.relayRecommendations(for: $0).relays.isEmpty
        })
        store.pinnedItem = relayCandidate
        if let rc = relayCandidate {
            interactionState.hoveredRowID = "overview-\(rc.id)"
            interactionState.hoveredRowHorizonDays = 8.0
        }
        try? await Task.sleep(nanoseconds: 180_000_000)
        renderSnapshot(named: "v2_3_relay_detail_card.png", in: directory)

        // State 4: Clipboard Share Card
        if let shareTarget = relayCandidate {
            ShareCardRenderer.copyShareCardToClipboard(
                item: shareTarget,
                store: store,
                interactionState: interactionState
            )
            if let clipPNG = NSPasteboard.general.data(forType: .png) {
                try? clipPNG.write(to: directory.appendingPathComponent("v2_4_clipboard_share_card.png"), options: .atomic)
            }
        }

        // Stress Test 1: 10-Domain Filter Matrix Open (verifying official CCF 1-10 order DS..MX & zero SE bias button)
        store.toastMessage = nil
        store.preferences.enabledDomains = Set(CCFDomain.allCases)
        store.isShowingDomainPopover = true
        if let target = relayCandidate ?? store.conferenceItems.first {
            store.activeSprint = ActiveSprintConfig(
                targetWatchKey: target.watchKey,
                targetItemID: target.id,
                targetDisplayTitle: "\(target.abbr) \(target.yearLabel ?? "")"
            )
            store.pinnedItem = target
        }
        try? await Task.sleep(nanoseconds: 180_000_000)
        renderSnapshot(named: "stress_1_domain_drawer_single_se.png", in: directory)

        // Stress Test 2: Settings Overlay (verifying neutral notification toggle & zero SE priority toggle)
        store.activeSprint = nil
        store.isShowingDomainPopover = false
        store.isShowingSettings = true
        try? await Task.sleep(nanoseconds: 180_000_000)
        renderSnapshot(named: "stress_2_settings_overlay.png", in: directory)

        // State 5: Research Work & Multi-Venue Submission Journey Timeline Card (Pan-CS Example)
        store.isShowingSettings = false
        store.preferences.enabledDomains = Set(CCFDomain.allCases)
        let now = Date()
        let demoWork = ResearchWorkProject(
            title: "GraphRAG: 面向知识密集推理的高效检索增强",
            currentVenueAbbr: "TPAMI",
            domain: .AI,
            currentRank: .A,
            nextDeadline: now.addingTimeInterval(28 * 86400 + 5 * 3600),
            createdAt: now.addingTimeInterval(-125 * 86400),
            events: [
                SubmissionJourneyEvent(
                    kind: .submitted,
                    timestamp: now.addingTimeInterval(-120 * 86400),
                    venueAbbr: "NeurIPS",
                    rank: .A,
                    manuscriptID: "#4812",
                    note: "NeurIPS Main Track 初稿投递"
                ),
                SubmissionJourneyEvent(
                    kind: .rebuttalSubmitted,
                    timestamp: now.addingTimeInterval(-72 * 86400),
                    venueAbbr: "NeurIPS",
                    rank: .A,
                    reviewScores: "6 / 5 / 4 / 6",
                    note: "提交 Author Rebuttal 补充长上下文检索延迟消融实验"
                ),
                SubmissionJourneyEvent(
                    kind: .rejected,
                    timestamp: now.addingTimeInterval(-50 * 86400),
                    venueAbbr: "NeurIPS",
                    rank: .A,
                    reviewScores: "Borderline",
                    note: "未录用；吸收 AC 建议增加多跳推理理论边界分析后转投顶刊"
                ),
                SubmissionJourneyEvent(
                    kind: .submitted,
                    timestamp: now.addingTimeInterval(-32 * 86400),
                    venueAbbr: "TPAMI",
                    rank: .A,
                    manuscriptID: "TPAMI-2026-10-2194",
                    note: "重构扩展为 16 页长文正式转投 IEEE TPAMI"
                ),
                SubmissionJourneyEvent(
                    kind: .majorRevision,
                    timestamp: now.addingTimeInterval(-2 * 86400),
                    venueAbbr: "TPAMI",
                    rank: .A,
                    reviewScores: "Major / Minor / Minor",
                    note: "一审返回大修，三位审稿人评价积极，需在 30 天内补充跨领域基准对比"
                )
            ]
        )
        store.researchWorks = [demoWork]
        store.expandedSections = [.revisions, .overview]
        store.activeSection = .revisions
        store.pinnedItem = store.personalRevisionItems.first
        try? await Task.sleep(nanoseconds: 200_000_000)
        renderSnapshot(named: "v2_5_paper_journey_timeline.png", in: directory)

        // State 6: Accepted Celebration Foil Confetti + Cursor Specular Rim + Live ECG Phosphor Sweep
        store.appendJourneyEvent(
            toWorkID: demoWork.id,
            kind: .accepted,
            eventDate: now,
            venueAbbr: "TPAMI",
            domain: .AI,
            rank: .A,
            manuscriptID: "TPAMI-2026-10-2194",
            reviewScores: "Accept",
            note: "二审全票通过正式录用！"
        )
        interactionState.fixedMotionSnapshotPhase = 0.46
        interactionState.fixedCelebrationSnapshotElapsed = 0.36
        interactionState.activeCelebrationSeeds = MotionEffectsMath.generateCelebrationSeeds(count: 38, burstToken: 7)
        interactionState.cursorCanvasPoint = CGPoint(x: 338, y: 128)
        try? await Task.sleep(nanoseconds: 160_000_000)
        renderSnapshot(named: "v2_6_pulse_and_celebration.png", in: directory)
        interactionState.fixedMotionSnapshotPhase = nil
        interactionState.fixedCelebrationSnapshotElapsed = nil
        interactionState.activeCelebrationStart = nil
        interactionState.activeCelebrationSeeds = []
        interactionState.cursorCanvasPoint = nil
        store.toastMessage = nil

        // State 7: Academic Pulse Calendar (Watched Conferences 4-Stage + Personal Submission History & Deadlines + Dual-Island Detail)
        let curYM = CalendarDayKey(date: now)
        let sameMonthConfs = (store.conferenceItems + store.notificationItems).filter { item in
            item.stages.contains { st in
                guard let d = st.date else { return false }
                let k = CalendarDayKey(date: d)
                return k.year == curYM.year && k.month == curYM.month
            }
        }
        for c in sameMonthConfs.prefix(3) {
            store.preferences.watchedVenueKeys.insert(c.watchKey)
        }
        let demoWork2 = ResearchWorkProject(
            title: "ZeroCopy-RPC: 面向 CXL 共享内存池的低延迟序列化协议",
            currentVenueAbbr: "OSDI",
            domain: .DS,
            currentRank: .A,
            nextDeadline: now.addingTimeInterval(6 * 86400 + 8 * 3600),
            createdAt: now.addingTimeInterval(-18 * 86400),
            events: [
                SubmissionJourneyEvent(
                    kind: .abstractRegistered,
                    timestamp: now.addingTimeInterval(-10 * 86400),
                    venueAbbr: "OSDI",
                    rank: .A,
                    manuscriptID: "#309",
                    note: "完成 OSDI 摘要注册与作者冲突声明"
                )
            ]
        )
        store.researchWorks = [demoWork2, store.researchWorks[0]]
        store.recomputeAll()
        store.openCalendarView(scope: .all, focusDate: now, pinLinkedItem: store.personalRevisionItems.first)
        try? await Task.sleep(nanoseconds: 200_000_000)
        renderSnapshot(named: "v2_7_academic_calendar.png", in: directory)
    }

    private func renderSnapshot(named fileName: String, in directory: URL) {
        let previewSize = NSSize(width: 716, height: 706)
        let previewScene = ZStack(alignment: .topLeading) {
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
        .environment(\.useInWindowGlassPreview, true)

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

        // 6. Frozen top domain menu ("SC学科") & click-outside dismissal
        store.isExpanded = true
        store.preferences.enabledDomains = [.SC]
        store.expandedSections = Set(SidebarSection.allCases)
        store.isShowingDomainPopover = true
        panel.contentView?.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))

        let btnRect = interactionState.domainPopoverButtonRect
        let menuRect = interactionState.domainPopoverMenuRect
        verify(!btnRect.isEmpty && !menuRect.isEmpty,
               "Domain filter button (\(btnRect)) and frozen menu (\(menuRect)) report valid hit rects")
        verify(menuRect.minY >= btnRect.maxY - 2.0 && menuRect.minY <= btnRect.maxY + 24.0,
               "Domain filter menu stays frozen directly beneath quickFilterStrip (btnMaxY=\(btnRect.maxY), menuMinY=\(menuRect.minY))")

        // Click inside menu header/background keeps menu open
        let insideCanvasPt = CGPoint(x: menuRect.minX + 18, y: menuRect.minY + 14)
        let insideWinLoc = NSPoint(x: insideCanvasPt.x, y: FloatingGlassPanel.canvasSize.height - insideCanvasPt.y)
        if let downIn = NSEvent.mouseEvent(
            with: .leftMouseDown, location: insideWinLoc, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
            context: nil, eventNumber: 101, clickCount: 1, pressure: 1.0
        ), let upIn = NSEvent.mouseEvent(
            with: .leftMouseUp, location: insideWinLoc, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime + 0.02, windowNumber: panel.windowNumber,
            context: nil, eventNumber: 102, clickCount: 1, pressure: 0.0
        ) {
            panel.sendEvent(downIn)
            panel.sendEvent(upIn)
        }
        verify(store.isShowingDomainPopover == true, "Clicking inside domain menu keeps it expanded")

        // Click outside menu (e.g., list area below menu) collapses it without clicking the 'SC学科' button
        let outsideCanvasPt = CGPoint(x: menuRect.midX, y: min(FloatingGlassPanel.canvasSize.height - 80, menuRect.maxY + 60))
        let outsideWinLoc = NSPoint(x: outsideCanvasPt.x, y: FloatingGlassPanel.canvasSize.height - outsideCanvasPt.y)
        if let downOut = NSEvent.mouseEvent(
            with: .leftMouseDown, location: outsideWinLoc, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime + 0.05, windowNumber: panel.windowNumber,
            context: nil, eventNumber: 103, clickCount: 1, pressure: 1.0
        ), let upOut = NSEvent.mouseEvent(
            with: .leftMouseUp, location: outsideWinLoc, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime + 0.07, windowNumber: panel.windowNumber,
            context: nil, eventNumber: 104, clickCount: 1, pressure: 0.0
        ) {
            panel.sendEvent(downOut)
            panel.sendEvent(upOut)
        }
        verify(store.isShowingDomainPopover == false, "Clicking outside domain menu collapses it automatically")

        // 7. Disconnected External Monitor Void-Space Recovery & Desktop-Pin Summon Elevation
        store.preferences.edgeDockSide = .none
        panel.setFrameOrigin(NSPoint(x: -9600, y: 4200))
        let offscreenIsland = interactionState.visibleMainIslandScreenRect()
        let screenSnap = PanelInteractionState.monitorSnapshot(for: screen)
        verify(!MultiMonitorPlacementEngine.isIslandClearlyVisible(islandRect: offscreenIsland, on: screenSnap),
               "Simulated unplugged-monitor origin (-9600, 4200) places island outside active screen")

        // Clicking menu bar on active `screen` while panel is "visible" off-screen MUST summon it onto `screen` (NOT hide it!)
        interactionState.toggleVisibilityFromShortcutOrMenuBar(onScreen: screen)
        let recoveredIsland = interactionState.visibleMainIslandScreenRect()
        verify(panel.isVisible == true && MultiMonitorPlacementEngine.isIslandClearlyVisible(islandRect: recoveredIsland, on: screenSnap, minimumFraction: 0.98),
               "Menu bar click while panel is stranded off-screen summons & clamps visible island 100% onto clicked screen (\(recoveredIsland))")

        // Desktop-pinned buried panel summon temporary elevation & drop-back
        store.preferences.windowPinMode = .desktopPinned
        panel.applyPinMode(.desktopPinned, temporarilyRaisedForSummon: false)
        interactionState.toggleVisibilityFromShortcutOrMenuBar(onScreen: screen)
        verify(panel.isVisible == true && interactionState.isTemporarilyRaisedAboveWindows == true && panel.level == .floating,
               "Menu bar summon in desktopPinned mode temporarily elevates panel above covering windows")
        interactionState.dropTemporaryDesktopPinElevationIfNeeded()
        verify(interactionState.isTemporarilyRaisedAboveWindows == false && panel.level != .floating,
               "Clicking back into external app restores desktopPinned panel quietly to wallpaper level")
        store.preferences.windowPinMode = .alwaysOnTop
        panel.applyPinMode(.alwaysOnTop)

        // 8. Row-2 -> Row-1 Hover Handoff Stability, Rock-Steady Detail Card In-Place Switch & Detail-to-Row Return Guard
        store.enableAllTenDomains()
        store.pinnedItem = nil
        store.hoveredItem = nil
        interactionState.activeChoreographedItemID = nil
        if store.conferenceItems.count >= 2 {
            let conf1 = store.conferenceItems[0]
            let conf2 = store.conferenceItems[1]
            let key1 = "conferences-\(conf1.id)"
            let key2 = "conferences-\(conf2.id)"

            // First hover on Row 2 opens Detail Card; then slide Row 2 (exit) -> Row 1 (enter) across seam
            interactionState.handleRowHoverChanged(inside: true, rowKey: key2, item: conf2, horizonDays: 14, in: store)
            interactionState.handleRowHoverChanged(inside: false, rowKey: key2, item: conf2, horizonDays: 14, in: store)
            interactionState.handleRowHoverChanged(inside: true, rowKey: key1, item: conf1, horizonDays: 7, in: store)

            let immediateSteady = (interactionState.hoveredRowID == key1) &&
                (store.hoveredItem?.id == conf1.id) &&
                interactionState.detailStage1CardSettled &&
                interactionState.detailStage2HeroUnblurred

            RunLoop.current.run(until: Date().addingTimeInterval(0.09))
            verify(immediateSteady && interactionState.hoveredRowID == key1 && store.hoveredItem?.id == conf1.id,
                   "Sliding from Row 2 to Row 1 preserves seamless hover pill handoff and keeps open Detail Card 100% settled without opacity-0 flash")

            // Leaving Detail Card back onto Row 1 must NOT dismiss hoveredItem after 140ms timer expires
            interactionState.handleCursorInsideDetailCardChanged(true, in: store)
            interactionState.handleCursorInsideDetailCardChanged(false, in: store)
            RunLoop.current.run(until: Date().addingTimeInterval(0.18))
            verify(store.hoveredItem?.id == conf1.id,
                   "Returning cursor from Detail Card onto Row 1 prevents delayed 140ms timer from wiping out active hoveredItem")
        }

        return allPassed
    }
}

@main
struct PaperPulseMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = MainActor.assumeIsolated { PaperPulseAppDelegate() }
        app.delegate = delegate
        app.run()
    }
}
