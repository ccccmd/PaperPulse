import AppKit
import SwiftUI
import Carbon
import PaperPulseCore

@MainActor
public final class PanelInteractionState: ObservableObject {
    public static let canvasWidth: CGFloat = 676
    public static let canvasHeight: CGFloat = 690
    public static let collapsedWidth: CGFloat = 58
    public static let expandedWidth: CGFloat = 332
    public static let horizontalPad: CGFloat = 12
    public static let dockedEdgeGap: CGFloat = 6
    public static let magneticSnapZone: CGFloat = 46

    @Published public var interactiveRects: [CGRect] = []
    public var domainPopoverButtonRect: CGRect = .zero
    public var domainPopoverMenuRect: CGRect = .zero
    @Published public var flipDetailToLeft: Bool = false
    @Published public var previewSnapSide: EdgeDockSide = .none
    @Published public var isEdgeTucked: Bool = false
    @Published public var edgePeekAnticipation: Bool = false
    @Published public var isHoveringEdgeHandle: Bool = false
    @Published public var requestSearchFocusToken: Int = 0
    public var disableWindowStatePersistence: Bool = false
    public var disableDetailAnimationForSnapshots: Bool = false

    // 3-Stage Staggered Detail Card Choreography State
    @Published public var activeChoreographedItemID: String?
    @Published public var detailStage1CardSettled: Bool = true
    @Published public var detailStage2HeroUnblurred: Bool = true
    @Published public var detailStage3ChartTrim: CGFloat = 1.0
    @Published public var detailHeroDigitProgress: Double = 1.0

    // Dynamic Spatial Optics, Live ECG & Celebration Confetti State
    @Published public var cursorCanvasPoint: CGPoint?
    @Published public var isPanelVisibleForMotion: Bool = true
    @Published public var activeCelebrationStart: Date?
    @Published public var activeCelebrationSeeds: [CelebrationParticleSeed] = []
    @Published public var activeIgnitionStart: Date?
    @Published public var activeIgnitionIsEmerald: Bool = false
    public var fixedMotionSnapshotPhase: Double?
    public var fixedCelebrationSnapshotElapsed: Double?
    private var digitRollTask: Task<Void, Never>?
    private var celebrationCleanupTask: Task<Void, Never>?
    private var ignitionCleanupTask: Task<Void, Never>?

    @Published public var hoveredRailKey: String?
    @Published public var hoveredRowID: String?
    @Published public var hoveredRowHorizonDays: Double?
    @Published public var journalSubTab: Int = 0
    @Published public var hoveredChartYear: Int?
    @Published public var isCursorInsideDetailCard: Bool = false

    // Add / Update Research Work & Submission Journey Form Draft State (100% Domain-Neutral Defaults)
    @Published public var draftWorkMode: Int = 0 // 0: 新建科研工作, 1: 已有工作记录新进展/转投
    @Published public var draftSelectedWorkID: String = ""
    @Published public var draftEventKind: SubmissionEventKind = .drafting
    @Published public var draftEventDate: Date = Date()
    @Published public var draftHasNextDeadline: Bool = true
    @Published public var draftManuscriptID: String = ""
    @Published public var draftReviewScores: String = ""
    @Published public var draftVenueAbbr: String = ""
    @Published public var draftPaperTitle: String = ""
    @Published public var draftDomain: CCFDomain = .DS
    @Published public var draftRank: CCFRank = .A
    @Published public var draftStageLabel: String = "Major Revision (R1)"
    @Published public var draftDeadlineDate: Date = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
    @Published public var draftNotes: String = ""

    public weak var panel: FloatingGlassPanel?
    public weak var store: CCFDataStore?

    private var autoHideTimer: Timer?
    private var globalMouseDownMonitor: Any?
    private var appResignActiveObserver: NSObjectProtocol?
    private var cursorOutsideTicks: Int = 0
    private var lastTuckTimestamp: Date = .distantPast

    public init() {
        startAutoHideMonitor()
        startOutsideDomainPopoverDismissMonitors()
    }

    public var isDynamicEffectsEnabled: Bool {
        guard let store else { return true }
        if !store.preferences.enableDynamicEffects { return false }
        if fixedMotionSnapshotPhase != nil || fixedCelebrationSnapshotElapsed != nil { return true }
        return !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    public var shouldRunAmbientMotion: Bool {
        if fixedMotionSnapshotPhase != nil { return false }
        if disableDetailAnimationForSnapshots || GlassTheme.useInWindowPreviewMaterial { return false }
        return isPanelVisibleForMotion && !isEdgeTucked && isDynamicEffectsEnabled
    }

    public func triggerCelebration(burstToken: Int) {
        guard isDynamicEffectsEnabled else { return }
        celebrationCleanupTask?.cancel()
        activeCelebrationSeeds = MotionEffectsMath.generateCelebrationSeeds(count: 38, burstToken: burstToken)
        activeCelebrationStart = Date()
        HapticEngine.alignmentClick()
        celebrationCleanupTask = Task { @MainActor [weak self] in
            let nanos = UInt64((MotionEffectsMath.celebrationDuration + 0.08) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            self?.activeCelebrationStart = nil
        }
    }

    public func triggerSprintIgnition(isAllClear: Bool) {
        guard isDynamicEffectsEnabled else { return }
        ignitionCleanupTask?.cancel()
        activeIgnitionIsEmerald = isAllClear
        activeIgnitionStart = Date()
        HapticEngine.alignmentClick()
        ignitionCleanupTask = Task { @MainActor [weak self] in
            let nanos = UInt64((MotionEffectsMath.ignitionSweepDuration + 0.08) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            self?.activeIgnitionStart = nil
        }
    }

    public func updateCursorCanvasPoint(_ pt: CGPoint?) {
        guard isDynamicEffectsEnabled else {
            if cursorCanvasPoint != nil { cursorCanvasPoint = nil }
            return
        }
        if let pt, let prev = cursorCanvasPoint {
            if hypot(pt.x - prev.x, pt.y - prev.y) < 2.2 { return }
        }
        cursorCanvasPoint = pt
    }

    public func invalidateTimers() {
        digitRollTask?.cancel()
        celebrationCleanupTask?.cancel()
        ignitionCleanupTask?.cancel()
        autoHideTimer?.invalidate()
        autoHideTimer = nil
        if let monitor = globalMouseDownMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseDownMonitor = nil
        }
        if let observer = appResignActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            appResignActiveObserver = nil
        }
    }

    public func isPointInsideDomainPopoverMenu(_ canvasPoint: CGPoint) -> Bool {
        guard store?.isShowingDomainPopover == true, !domainPopoverMenuRect.isEmpty else {
            return false
        }
        return domainPopoverMenuRect.insetBy(dx: -2, dy: -2).contains(canvasPoint)
    }

    public func isPointInsideDomainPopoverButton(_ canvasPoint: CGPoint) -> Bool {
        guard !domainPopoverButtonRect.isEmpty else {
            return false
        }
        return domainPopoverButtonRect.insetBy(dx: -3, dy: -3).contains(canvasPoint)
    }

    public func isPointInsideDomainPopoverOrToggle(_ canvasPoint: CGPoint) -> Bool {
        isPointInsideDomainPopoverMenu(canvasPoint) || isPointInsideDomainPopoverButton(canvasPoint)
    }

    public func dismissDomainPopoverAnimated() {
        guard let store, store.isShowingDomainPopover else { return }
        withAnimation(GlassTheme.quintOutAnimation) {
            store.isShowingDomainPopover = false
        }
    }

    private func startOutsideDomainPopoverDismissMonitors() {
        globalMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self,
                      !self.disableWindowStatePersistence,
                      let store = self.store,
                      store.isShowingDomainPopover else {
                    return
                }
                if let panel = self.panel, panel.isVisible {
                    let mouseScreen = NSEvent.mouseLocation
                    let winFrame = panel.frame
                    let canvasPt = CGPoint(
                        x: mouseScreen.x - winFrame.minX,
                        y: winFrame.maxY - mouseScreen.y
                    )
                    if self.isPointInsideDomainPopoverOrToggle(canvasPt) {
                        return
                    }
                }
                self.dismissDomainPopoverAnimated()
            }
        }

        appResignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.disableWindowStatePersistence else { return }
                self.dismissDomainPopoverAnimated()
            }
        }
    }

    public var currentMainIslandWidth: CGFloat {
        guard let store else { return Self.expandedWidth }
        return store.isExpanded ? Self.expandedWidth : Self.collapsedWidth
    }

    public func resetRevisionDraft(from store: CCFDataStore) {
        draftVenueAbbr = store.prefilledRevisionVenue
        draftDomain = store.prefilledRevisionDomain
        draftRank = store.prefilledRevisionRank
        draftEventDate = store.prefilledEventDate ?? Date()
        draftManuscriptID = ""
        draftReviewScores = ""
        draftNotes = ""

        if let editWorkID = store.editingWorkIDForNewEvent,
           let work = store.researchWorks.first(where: { $0.id == editWorkID }) {
            draftWorkMode = 1
            draftSelectedWorkID = work.id
            draftPaperTitle = work.title
            draftEventKind = Self.suggestedNextEventKind(after: work.latestEvent?.kind)
            draftHasNextDeadline = draftEventKind.expectsFollowUpDeadline
            if let preDDL = store.prefilledTargetDeadline, preDDL > Date() {
                draftDeadlineDate = preDDL
            } else {
                draftDeadlineDate = Calendar.current.date(byAdding: .day, value: draftEventKind.defaultFollowUpDays, to: Date()) ?? Date()
            }
        } else {
            draftWorkMode = 0
            draftSelectedWorkID = store.researchWorks.first(where: { !$0.isArchived })?.id ?? ""
            draftPaperTitle = ""
            draftEventKind = .drafting
            draftHasNextDeadline = true
            if let preDDL = store.prefilledTargetDeadline, preDDL > Date() {
                draftDeadlineDate = preDDL
            } else if let sug = store.suggestedDeadline(forVenueAbbr: draftVenueAbbr), sug > Date() {
                draftDeadlineDate = sug
            } else {
                draftDeadlineDate = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
            }
        }
    }

    private static func suggestedNextEventKind(after previous: SubmissionEventKind?) -> SubmissionEventKind {
        guard let previous else { return .submitted }
        switch previous {
        case .drafting: return .submitted
        case .abstractRegistered: return .submitted
        case .submitted: return .rebuttalSubmitted
        case .rebuttalSubmitted: return .accepted
        case .majorRevision, .minorRevision: return .revisionSubmitted
        case .revisionSubmitted: return .accepted
        case .rejected, .withdrawn: return .submitted
        case .accepted: return .cameraReady
        case .cameraReady: return .cameraReady
        }
    }

    public func focusWindowForTextInput(requestSearchBarFocus: Bool = false) {
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
        if requestSearchBarFocus {
            requestSearchFocusToken &+= 1
        }
    }

    /// 当从 58pt 窄胶囊展开为 332pt 完整侧栏时，校验并修正屏幕左右边界，防止在右侧边缘展开时溢出屏幕外
    public func ensureExpandedIslandWithinScreenBounds() {
        guard let panel, let screen = activeScreen() else { return }
        if let side = store?.preferences.edgeDockSide, side != .none {
            snapToEdge(side, animated: true, showFeedback: false)
            return
        }
        let vis = screen.visibleFrame
        var origin = panel.frame.origin
        let range = mainIslandScreenRangeX(forWindowMinX: origin.x)
        if range.maxX > vis.maxX - Self.dockedEdgeGap {
            origin.x -= (range.maxX - (vis.maxX - Self.dockedEdgeGap))
            if origin.x + Self.canvasWidth * 0.5 > vis.midX {
                flipDetailToLeft = true
            }
            panel.setFrameOrigin(origin)
            saveWindowState(origin: origin)
        } else if range.minX < vis.minX + Self.dockedEdgeGap {
            origin.x += ((vis.minX + Self.dockedEdgeGap) - range.minX)
            panel.setFrameOrigin(origin)
            saveWindowState(origin: origin)
        }
    }

    // MARK: - Exact Screen Geometry of Visible Main Glass Island

    public func mainIslandScreenRangeX(forWindowMinX winX: CGFloat, flipLeft: Bool? = nil) -> (minX: CGFloat, maxX: CGFloat) {
        let flip = flipLeft ?? flipDetailToLeft
        let w = currentMainIslandWidth
        if flip {
            let maxX = winX + Self.canvasWidth - Self.horizontalPad
            return (maxX - w, maxX)
        } else {
            let minX = winX + Self.horizontalPad
            return (minX, minX + w)
        }
    }

    private func activeScreen(for windowFrame: NSRect? = nil) -> NSScreen? {
        if let f = windowFrame {
            let center = NSPoint(x: f.midX, y: f.midY)
            if let match = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
                return match
            }
            if let overlap = NSScreen.screens.first(where: { $0.frame.intersects(f) }) {
                return overlap
            }
        }
        return panel?.screen ?? NSScreen.main ?? NSScreen.screens.first
    }

    // MARK: - Live Dragging with Zero-Jump Flip Compensation & Magnetic Edge Preview

    public func dragWindow(toProposedOrigin proposed: NSPoint, adjustAnchorOrigin anchorOrigin: inout NSPoint) {
        guard let panel else { return }
        if isEdgeTucked {
            isEdgeTucked = false
        }

        var winOrigin = proposed
        let w = currentMainIslandWidth
        let range = mainIslandScreenRangeX(forWindowMinX: winOrigin.x)
        let islandCenterX = (range.minX + range.maxX) * 0.5

        if let screen = activeScreen(for: NSRect(origin: winOrigin, size: FloatingGlassPanel.canvasSize)) {
            let vis = screen.visibleFrame
            winOrigin.y = min(max(vis.minY - Self.canvasHeight + 140, winOrigin.y), vis.maxY - 80)

            let midX = vis.midX
            let desiredFlip: Bool
            if islandCenterX > midX + 36 {
                desiredFlip = true
            } else if islandCenterX < midX - 36 {
                desiredFlip = false
            } else {
                desiredFlip = flipDetailToLeft
            }

            if desiredFlip != flipDetailToLeft {
                let shift = Self.canvasWidth - 2 * Self.horizontalPad - w
                if desiredFlip {
                    winOrigin.x -= shift
                    anchorOrigin.x -= shift
                } else {
                    winOrigin.x += shift
                    anchorOrigin.x += shift
                }
                flipDetailToLeft = desiredFlip
            }

            let updatedRange = mainIslandScreenRangeX(forWindowMinX: winOrigin.x)
            let distLeft = updatedRange.minX - vis.minX
            let distRight = vis.maxX - updatedRange.maxX

            if distLeft <= Self.magneticSnapZone {
                if previewSnapSide != .left {
                    previewSnapSide = .left
                    HapticEngine.alignmentClick()
                }
                if distLeft < 18 {
                    winOrigin.x = vis.minX + Self.dockedEdgeGap - Self.horizontalPad
                }
            } else if distRight <= Self.magneticSnapZone {
                if previewSnapSide != .right {
                    previewSnapSide = .right
                    HapticEngine.alignmentClick()
                }
                if distRight < 18 {
                    winOrigin.x = vis.maxX - Self.dockedEdgeGap - (Self.canvasWidth - Self.horizontalPad)
                }
            } else {
                previewSnapSide = .none
            }
        }

        panel.setFrameOrigin(winOrigin)
    }

    public func completeWindowDrag() {
        guard let panel else { return }
        let snapTarget = previewSnapSide
        previewSnapSide = .none

        if snapTarget == .left || snapTarget == .right {
            snapToEdge(snapTarget, animated: true)
        } else {
            store?.preferences.edgeDockSide = .none
            saveWindowState(origin: panel.frame.origin)
        }
    }

    // MARK: - Magnetic Screen-Edge Snapping & Auto-Hide Tuck

    public func snapToEdge(_ side: EdgeDockSide, animated: Bool = true, showFeedback: Bool = true) {
        guard let panel, let screen = activeScreen() else { return }
        let vis = screen.visibleFrame
        isEdgeTucked = false
        cursorOutsideTicks = 0

        let targetX: CGFloat
        switch side {
        case .left:
            flipDetailToLeft = false
            targetX = vis.minX + Self.dockedEdgeGap - Self.horizontalPad
        case .right:
            flipDetailToLeft = true
            targetX = vis.maxX - Self.dockedEdgeGap - (Self.canvasWidth - Self.horizontalPad)
        case .none:
            store?.preferences.edgeDockSide = .none
            saveWindowState(origin: panel.frame.origin)
            return
        }

        let clampedY = min(max(vis.minY + 12, panel.frame.origin.y), vis.maxY - Self.canvasHeight - 8)
        let targetOrigin = NSPoint(x: targetX, y: clampedY)

        store?.preferences.edgeDockSide = side
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }

        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrameOrigin(targetOrigin)
            }
        } else {
            panel.setFrameOrigin(targetOrigin)
        }

        saveWindowState(origin: targetOrigin)
        if showFeedback {
            HapticEngine.alignmentClick()
            store?.showToast(side == .left ? "⇤ 已吸附到屏幕左侧边缘" : "⇥ 已吸附到屏幕右侧边缘")
        }
    }

    public func snapToNearestEdgeAndTuck() {
        guard let panel, let screen = activeScreen() else { return }
        var side = store?.preferences.edgeDockSide ?? .none
        if side == .none {
            let range = mainIslandScreenRangeX(forWindowMinX: panel.frame.minX)
            let center = (range.minX + range.maxX) * 0.5
            side = (center <= screen.visibleFrame.midX) ? .left : .right
            store?.preferences.edgeDockSide = side
        }
        tuckToDockedEdge(side: side)
    }

    public func tuckToDockedEdge(side explicitSide: EdgeDockSide? = nil) {
        guard let panel, let screen = activeScreen() else { return }
        panel.resetDragStateIfNeeded()
        let side = explicitSide ?? store?.preferences.edgeDockSide ?? .left
        guard side != .none else {
            snapToNearestEdgeAndTuck()
            return
        }

        let vis = screen.visibleFrame
        store?.pinnedItem = nil
        store?.hoveredItem = nil
        store?.isShowingDomainPopover = false
        flipDetailToLeft = (side == .right)

        let targetX: CGFloat = (side == .left)
            ? vis.minX
            : (vis.maxX - Self.canvasWidth)
        let clampedY = min(max(vis.minY + 20, panel.frame.origin.y), vis.maxY - Self.canvasHeight - 10)
        lastTuckTimestamp = Date()
        isHoveringEdgeHandle = false

        withAnimation(GlassTheme.quintOutAnimation) {
            isEdgeTucked = true
            edgePeekAnticipation = false
        }
        HapticEngine.alignmentClick()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.20
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrameOrigin(NSPoint(x: targetX, y: clampedY))
        }
    }

    public func untuckFromEdge(fromHover: Bool = false) {
        guard isEdgeTucked else { return }
        if fromHover && Date().timeIntervalSince(lastTuckTimestamp) < 0.45 {
            return
        }
        let side = store?.preferences.edgeDockSide ?? (flipDetailToLeft ? .right : .left)
        cursorOutsideTicks = 0
        edgePeekAnticipation = false
        isHoveringEdgeHandle = false
        HapticEngine.alignmentClick()
        withAnimation(GlassTheme.quintOutAnimation) {
            isEdgeTucked = false
        }
        snapToEdge(side == .none ? .left : side, animated: true, showFeedback: false)
    }

    // MARK: - Complete Hide & Summon

    public func hideCompletelyToMenuBar() {
        panel?.resetDragStateIfNeeded()
        isPanelVisibleForMotion = false
        cursorCanvasPoint = nil
        store?.pinnedItem = nil
        store?.hoveredItem = nil
        store?.isShowingDomainPopover = false
        panel?.orderOut(nil)
    }

    public func showPanelFromMenuBarOrHotkey() {
        guard let panel else { return }
        isPanelVisibleForMotion = true
        if isEdgeTucked {
            panel.orderFrontRegardless()
            untuckFromEdge()
        } else {
            panel.orderFrontRegardless()
            if let side = store?.preferences.edgeDockSide, side != .none {
                snapToEdge(side, animated: false, showFeedback: false)
            }
        }
    }

    public func toggleVisibilityFromShortcutOrMenuBar() {
        guard let panel else { return }
        if !panel.isVisible || isEdgeTucked {
            showPanelFromMenuBarOrHotkey()
        } else {
            hideCompletelyToMenuBar()
        }
    }

    public func restoreSavedPositionOnLaunch() {
        guard let panel else { return }
        if let side = store?.preferences.edgeDockSide, side != .none {
            snapToEdge(side, animated: false, showFeedback: false)
            return
        }
        if UserDefaults.standard.object(forKey: "paperpulse.win.flipLeft") != nil {
            flipDetailToLeft = UserDefaults.standard.bool(forKey: "paperpulse.win.flipLeft")
        } else {
            flipDetailToLeft = UserDefaults.standard.bool(forKey: "ccfglass.win.flipLeft")
        }
        if let screen = activeScreen(for: panel.frame) {
            let range = mainIslandScreenRangeX(forWindowMinX: panel.frame.minX)
            if range.maxX > screen.visibleFrame.maxX + 20 || range.minX < screen.visibleFrame.minX - 20 {
                snapToEdge(.left, animated: false, showFeedback: false)
                store?.preferences.edgeDockSide = .none
            }
        }
    }

    public func saveWindowState(origin: NSPoint) {
        guard !disableWindowStatePersistence else { return }
        UserDefaults.standard.set(Double(origin.x), forKey: "paperpulse.win.x")
        UserDefaults.standard.set(Double(origin.y), forKey: "paperpulse.win.y")
        UserDefaults.standard.set(flipDetailToLeft, forKey: "paperpulse.win.flipLeft")
        UserDefaults.standard.set(true, forKey: "paperpulse.win.hasSavedOrigin")
    }

    // MARK: - 3-Stage Staggered Detail Card Settle Choreography

    public func triggerDetailChoreography(for itemID: String) {
        if !isDynamicEffectsEnabled || disableDetailAnimationForSnapshots || GlassTheme.useInWindowPreviewMaterial {
            activeChoreographedItemID = itemID
            detailStage1CardSettled = true
            detailStage2HeroUnblurred = true
            detailStage3ChartTrim = 1.0
            detailHeroDigitProgress = 1.0
            return
        }
        guard activeChoreographedItemID != itemID else { return }
        activeChoreographedItemID = itemID
        hoveredChartYear = nil
        digitRollTask?.cancel()

        detailStage1CardSettled = false
        detailStage2HeroUnblurred = false
        detailStage3ChartTrim = 0.0
        detailHeroDigitProgress = 0.12

        withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.26)) {
            detailStage1CardSettled = true
        }

        // Smooth 60fps Ease-Out-Expo rolling odometer for primary countdown digits
        digitRollTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 35_000_000)
            guard let self, self.activeChoreographedItemID == itemID else { return }
            let start = ProcessInfo.processInfo.systemUptime
            let dur = 0.28
            while !Task.isCancelled {
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                let t = min(1.0, max(0.0, elapsed / dur))
                self.detailHeroDigitProgress = MotionEffectsMath.easeOutExpo(t)
                if t >= 1.0 { break }
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
            self.detailHeroDigitProgress = 1.0
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 45_000_000)
            guard let self, self.activeChoreographedItemID == itemID else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                self.detailStage2HeroUnblurred = true
            }
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 85_000_000)
            guard let self, self.activeChoreographedItemID == itemID else { return }
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.46)) {
                self.detailStage3ChartTrim = 1.0
            }
        }
    }

    // MARK: - Reliable Screen-Coordinate Auto-Hide & Edge Anticipation Monitor

    private func startAutoHideMonitor() {
        autoHideTimer = Timer.scheduledTimer(withTimeInterval: 0.20, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateAutoHideTick()
            }
        }
    }

    private func evaluateAutoHideTick() {
        let mirrored = CGDisplayIsInMirrorSet(CGMainDisplayID()) != 0
        store?.updateScreenMirroringState(mirrored)

        guard let panel, let store, panel.isVisible, NSApp.modalWindow == nil else {
            cursorOutsideTicks = 0
            return
        }

        if isEdgeTucked {
            if let screen = activeScreen() {
                let mouse = NSEvent.mouseLocation
                let vis = screen.visibleFrame
                let side = store.preferences.edgeDockSide
                let nearEdge: Bool
                if side == .right || flipDetailToLeft {
                    nearEdge = (vis.maxX - mouse.x) <= 44 && mouse.y >= panel.frame.minY && mouse.y <= panel.frame.maxY
                } else {
                    nearEdge = (mouse.x - vis.minX) <= 44 && mouse.y >= panel.frame.minY && mouse.y <= panel.frame.maxY
                }
                if edgePeekAnticipation != nearEdge {
                    withAnimation(.easeOut(duration: 0.16)) {
                        edgePeekAnticipation = nearEdge
                    }
                }
            }
            return
        }

        let mouseScreen = NSEvent.mouseLocation
        let winFrame = panel.frame
        let localX = mouseScreen.x - winFrame.minX
        let localTopDownY = winFrame.maxY - mouseScreen.y
        let pt = CGPoint(x: localX, y: localTopDownY)

        let insideAnyIsland = interactiveRects.contains { rect in
            rect.insetBy(dx: -20, dy: -20).contains(pt)
        }
        if !insideAnyIsland && cursorCanvasPoint != nil && fixedMotionSnapshotPhase == nil {
            cursorCanvasPoint = nil
        }

        guard !panel.isActivelyDraggingWindow,
              store.preferences.edgeDockSide != .none,
              store.preferences.autoHideWhenDocked,
              !store.isShowingAddRevision,
              !store.isShowingSettings else {
            cursorOutsideTicks = 0
            return
        }

        if panel.firstResponder is NSTextView {
            cursorOutsideTicks = 0
            return
        }

        if insideAnyIsland {
            cursorOutsideTicks = 0
        } else {
            cursorOutsideTicks += 1
            if cursorOutsideTicks >= 3 {
                cursorOutsideTicks = 0
                tuckToDockedEdge()
            }
        }
    }
}

/// 透明区域完全穿透鼠标点击的 HostingView，仅在可见毛玻璃卡片及外延按钮矩形内响应点击/悬停
public final class PassthroughHostingView<Content: View>: NSHostingView<Content> {
    public weak var interactionState: PanelInteractionState?

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        let rawLocal = convert(point, from: superview)
        let localPoint = isFlipped
            ? rawLocal
            : NSPoint(x: rawLocal.x, y: bounds.height - rawLocal.y)
        guard let state = interactionState else {
            return super.hitTest(point)
        }
        if state.interactiveRects.isEmpty {
            let fallbackRect = state.flipDetailToLeft
                ? CGRect(x: bounds.width - 360, y: 0, width: 360, height: bounds.height)
                : CGRect(x: 0, y: 0, width: 360, height: bounds.height)
            return fallbackRect.contains(localPoint) ? super.hitTest(point) : nil
        }
        // Use 12pt horizontal cushion so protruding CollapsedRailView expand nub (+8pt) is always clickable
        let hitInsideIsland = state.interactiveRects.contains { rect in
            rect.insetBy(dx: -12, dy: -10).contains(localPoint)
        }
        return hitInsideIsland ? super.hitTest(point) : nil
    }
}

/// 支持全区域拖拽、左右边缘磁吸、右键快捷菜单、多显示器坐标保护与 Esc 逐级关闭的透明悬浮 NSPanel
public final class FloatingGlassPanel: NSPanel {
    public static let canvasSize = NSSize(
        width: PanelInteractionState.canvasWidth,
        height: PanelInteractionState.canvasHeight
    )

    public weak var interactionState: PanelInteractionState?
    public var onRequestContextMenu: ((NSEvent) -> Void)?

    private var isEligibleForDrag: Bool = false
    public private(set) var isActivelyDraggingWindow: Bool = false
    private var shouldDismissDomainPopoverOnMouseUp: Bool = false
    private var mouseDownScreenPoint: NSPoint = .zero
    private var windowOriginAtMouseDown: NSPoint = .zero

    public init() {
        let primaryFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let defaultOrigin: NSPoint
        let hasNewOrigin = UserDefaults.standard.bool(forKey: "paperpulse.win.hasSavedOrigin")
        let hasLegacyOrigin = UserDefaults.standard.bool(forKey: "ccfglass.win.hasSavedOrigin")
        if hasNewOrigin || hasLegacyOrigin {
            let prefix = hasNewOrigin ? "paperpulse.win" : "ccfglass.win"
            let sx = UserDefaults.standard.double(forKey: "\(prefix).x")
            let sy = UserDefaults.standard.double(forKey: "\(prefix).y")
            let candidateRect = NSRect(origin: NSPoint(x: sx, y: sy), size: Self.canvasSize)
            let matchedScreen = NSScreen.screens.first(where: { $0.frame.intersects(candidateRect) })?.visibleFrame ?? primaryFrame
            defaultOrigin = NSPoint(
                x: sx,
                y: min(max(matchedScreen.minY - Self.canvasSize.height + 120, sy), matchedScreen.maxY - 80)
            )
        } else {
            defaultOrigin = NSPoint(
                x: primaryFrame.minX + 18,
                y: primaryFrame.maxY - Self.canvasSize.height - 20
            )
        }

        let initialRect = NSRect(origin: defaultOrigin, size: Self.canvasSize)
        super.init(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.isFloatingPanel = true
        self.becomesKeyOnlyIfNeeded = true
        self.hidesOnDeactivate = false
        self.isMovableByWindowBackground = false
        self.acceptsMouseMovedEvents = true
        self.animationBehavior = .utilityWindow
        applyPinMode(.alwaysOnTop)
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    public func resetDragStateIfNeeded() {
        if isActivelyDraggingWindow {
            NSCursor.pop()
            isActivelyDraggingWindow = false
        }
        isEligibleForDrag = false
        shouldDismissDomainPopoverOnMouseUp = false
    }

    public override func orderOut(_ sender: Any?) {
        resetDragStateIfNeeded()
        interactionState?.isPanelVisibleForMotion = false
        interactionState?.cursorCanvasPoint = nil
        super.orderOut(sender)
    }

    public func applyPinMode(_ mode: WindowPinMode) {
        switch mode {
        case .alwaysOnTop:
            self.level = .floating
            self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            self.orderFrontRegardless()
        case .desktopPinned:
            let desktopIconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
            self.level = NSWindow.Level(rawValue: desktopIconLevel + 1)
            self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            self.orderFrontRegardless()
        case .hotkeyOverlay:
            self.level = .floating
            self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        }
    }

    // MARK: - Unified AppKit Event Interceptor (Full-Panel Drag + Text Focus + Right-Click Menu + Esc Hierarchy)

    private func canvasPoint(for event: NSEvent) -> CGPoint {
        CGPoint(
            x: event.locationInWindow.x,
            y: Self.canvasSize.height - event.locationInWindow.y
        )
    }

    public override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            let pt = canvasPoint(for: event)
            let isOutsideDomainPopover: Bool = {
                guard let state = interactionState,
                      state.store?.isShowingDomainPopover == true else {
                    return false
                }
                return !state.isPointInsideDomainPopoverOrToggle(pt)
            }()

            if event.modifierFlags.contains(.control) {
                shouldDismissDomainPopoverOnMouseUp = false
                if isOutsideDomainPopover {
                    interactionState?.dismissDomainPopoverAnimated()
                }
                onRequestContextMenu?(event)
                return
            }
            let hitView = contentView?.hitTest(event.locationInWindow)
            if isTextEditableControl(hitView) {
                // Ensure nonactivating NSPanel promotes to key window so native TextField double-click & cursor positioning work seamlessly
                interactionState?.focusWindowForTextInput()
            }
            let bypassDrag = shouldBypassWindowDrag(for: hitView)
            if bypassDrag {
                isEligibleForDrag = false
                shouldDismissDomainPopoverOnMouseUp = false
            } else {
                isEligibleForDrag = true
                isActivelyDraggingWindow = false
                mouseDownScreenPoint = NSEvent.mouseLocation
                windowOriginAtMouseDown = self.frame.origin
                shouldDismissDomainPopoverOnMouseUp = isOutsideDomainPopover
            }
            super.sendEvent(event)
            if bypassDrag && isOutsideDomainPopover {
                interactionState?.dismissDomainPopoverAnimated()
            }

        case .leftMouseDragged:
            guard isEligibleForDrag else {
                super.sendEvent(event)
                return
            }
            let currentScreen = NSEvent.mouseLocation
            let dx = currentScreen.x - mouseDownScreenPoint.x
            let dy = currentScreen.y - mouseDownScreenPoint.y

            if !isActivelyDraggingWindow && hypot(dx, dy) >= 4.0 {
                isActivelyDraggingWindow = true
                NSCursor.closedHand.push()
                if let cancelUp = NSEvent.mouseEvent(
                    with: .leftMouseUp,
                    location: NSPoint(x: -500, y: -500),
                    modifierFlags: [],
                    timestamp: event.timestamp,
                    windowNumber: self.windowNumber,
                    context: nil,
                    eventNumber: event.eventNumber,
                    clickCount: 1,
                    pressure: 0
                ) {
                    super.sendEvent(cancelUp)
                }
            }

            if isActivelyDraggingWindow {
                let proposed = NSPoint(
                    x: windowOriginAtMouseDown.x + dx,
                    y: windowOriginAtMouseDown.y + dy
                )
                interactionState?.dragWindow(
                    toProposedOrigin: proposed,
                    adjustAnchorOrigin: &windowOriginAtMouseDown
                )
                return
            }
            super.sendEvent(event)

        case .leftMouseUp:
            let dismissAfterUp = shouldDismissDomainPopoverOnMouseUp
            shouldDismissDomainPopoverOnMouseUp = false
            if isActivelyDraggingWindow {
                NSCursor.pop()
                isActivelyDraggingWindow = false
                isEligibleForDrag = false
                interactionState?.completeWindowDrag()
                if dismissAfterUp {
                    interactionState?.dismissDomainPopoverAnimated()
                }
                return
            }
            isEligibleForDrag = false
            super.sendEvent(event)
            if dismissAfterUp {
                interactionState?.dismissDomainPopoverAnimated()
            }

        case .rightMouseDown:
            let pt = canvasPoint(for: event)
            if let state = interactionState,
               state.store?.isShowingDomainPopover == true,
               !state.isPointInsideDomainPopoverOrToggle(pt) {
                state.dismissDomainPopoverAnimated()
            }
            super.sendEvent(event)

        case .rightMouseUp:
            if contentView?.hitTest(event.locationInWindow) != nil {
                let pt = canvasPoint(for: event)
                if interactionState?.isPointInsideDomainPopoverMenu(pt) == true {
                    super.sendEvent(event)
                    return
                }
                if interactionState?.store?.isShowingDomainPopover == true,
                   interactionState?.isPointInsideDomainPopoverOrToggle(pt) == false {
                    interactionState?.dismissDomainPopoverAnimated()
                }
                onRequestContextMenu?(event)
                return
            }
            super.sendEvent(event)

        case .otherMouseDown:
            let pt = canvasPoint(for: event)
            if let state = interactionState,
               state.store?.isShowingDomainPopover == true,
               !state.isPointInsideDomainPopoverOrToggle(pt) {
                state.dismissDomainPopoverAnimated()
            }
            super.sendEvent(event)

        case .keyDown:
            // Esc (keyCode 53) closes overlays / drawers / search / detail card step-by-step before hiding panel
            if event.keyCode == 53, let store = interactionState?.store {
                if store.isShowingAddRevision {
                    store.isShowingAddRevision = false
                    store.editingWorkIDForNewEvent = nil
                    return
                } else if store.isShowingSettings {
                    store.isShowingSettings = false
                    return
                } else if store.isShowingDomainPopover {
                    interactionState?.dismissDomainPopoverAnimated()
                    return
                } else if !store.searchText.isEmpty {
                    store.searchText = ""
                    store.recomputeAll()
                    return
                } else if store.pinnedItem != nil {
                    store.pinnedItem = nil
                    return
                } else if store.isShowingCalendarView {
                    store.closeCalendarView()
                    return
                } else {
                    interactionState?.hideCompletelyToMenuBar()
                    return
                }
            }
            super.sendEvent(event)

        case .mouseMoved, .mouseEntered:
            let pt = canvasPoint(for: event)
            interactionState?.updateCursorCanvasPoint(pt)
            super.sendEvent(event)

        case .mouseExited:
            interactionState?.updateCursorCanvasPoint(nil)
            super.sendEvent(event)

        default:
            super.sendEvent(event)
        }
    }

    private func isTextEditableControl(_ view: NSView?) -> Bool {
        var cur = view
        while let v = cur {
            if v is NSTextView {
                return true
            }
            if let tf = v as? NSTextField, tf.isEditable {
                return true
            }
            let clsName = NSStringFromClass(type(of: v))
            if clsName.contains("TextField") || clsName.contains("TextEditor") {
                return true
            }
            cur = v.superview
        }
        return false
    }

    private func shouldBypassWindowDrag(for view: NSView?) -> Bool {
        var cur = view
        while let v = cur {
            if v is NSSlider || v is NSSwitch || v is NSTextView || v is NSDatePicker {
                return true
            }
            if let tf = v as? NSTextField, tf.isEditable {
                return true
            }
            let clsName = NSStringFromClass(type(of: v))
            if clsName.contains("Slider") ||
                clsName.contains("Switch") ||
                clsName.contains("Toggle") ||
                clsName.contains("TextField") ||
                clsName.contains("TextEditor") ||
                clsName.contains("DatePicker") {
                return true
            }
            cur = v.superview
        }
        return false
    }
}

// MARK: - System-Wide Global Hotkey Manager (⌘⇧D via Carbon RegisterEventHotKey, Zero TCC Prompt)

@MainActor
public final class GlobalHotKeyController {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private let onTrigger: () -> Void

    private static weak var activeInstance: GlobalHotKeyController?

    public init(onTrigger: @escaping () -> Void) {
        self.onTrigger = onTrigger
        Self.activeInstance = self
        registerCmdShiftD()
    }

    private func registerCmdShiftD() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, _, _ in
            Task { @MainActor in
                GlobalHotKeyController.activeInstance?.onTrigger()
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )

        let hotKeyID = EventHotKeyID(signature: OSType(0x50504C53), id: 1) // 'PPLS'
        RegisterEventHotKey(
            UInt32(kVK_ANSI_D),
            UInt32(cmdKey | shiftKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }
}
