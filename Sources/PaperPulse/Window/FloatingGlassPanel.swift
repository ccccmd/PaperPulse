import AppKit
import SwiftUI
import Carbon
import PaperPulseCore

/// 独立的高频光标镜面折射坐标状态（仅由玻璃边框光学层订阅，彻底隔离 `mouseMoved` 对 50+ 列表行与详情卡的无效重渲染）
@MainActor
public final class CursorOpticsState: ObservableObject {
    @Published public var cursorCanvasPoint: CGPoint?
    public init() {}
}

@MainActor
public final class PanelInteractionState: ObservableObject {
    public static let canvasWidth: CGFloat = 676
    public static let canvasHeight: CGFloat = 690
    public static let collapsedWidth: CGFloat = 58
    public static let expandedWidth: CGFloat = 332
    public static let horizontalPad: CGFloat = 12
    public static let dockedEdgeGap: CGFloat = 6
    public static let magneticSnapZone: CGFloat = 46

    /// 仅供 AppKit `PassthroughHostingView.hitTest` 与自动缩回定时器读取（绝不标记 `@Published`，防止详情卡高度变化引发级联重绘循环）
    public var interactiveRects: [CGRect] = []
    public let cursorOptics = CursorOpticsState()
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
    public var cursorCanvasPoint: CGPoint? {
        get { cursorOptics.cursorCanvasPoint }
        set { cursorOptics.cursorCanvasPoint = newValue }
    }
    @Published public var isPanelVisibleForMotion: Bool = true
    @Published public var activeCelebrationStart: Date?
    @Published public var activeCelebrationSeeds: [CelebrationParticleSeed] = []
    @Published public var activeIgnitionStart: Date?
    @Published public var activeIgnitionIsEmerald: Bool = false
    public var fixedMotionSnapshotPhase: Double?
    public var fixedCelebrationSnapshotElapsed: Double?
    private var digitRollTask: Task<Void, Never>?
    private var chartRevealTask: Task<Void, Never>?
    private var heroUnblurTask: Task<Void, Never>?
    private var celebrationCleanupTask: Task<Void, Never>?
    private var ignitionCleanupTask: Task<Void, Never>?
    private var rowHoverClearTask: Task<Void, Never>?
    private var railHoverClearTask: Task<Void, Never>?
    private var transientDetailDismissTask: Task<Void, Never>?
    private var edgeHandleHoverTask: Task<Void, Never>?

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

    @Published public private(set) var isTemporarilyRaisedAboveWindows: Bool = false
    private var autoHideTimer: Timer?
    private var globalMouseDownMonitor: Any?
    private var appResignActiveObserver: NSObjectProtocol?
    private var screenParametersObserver: NSObjectProtocol?
    private var cursorOutsideTicks: Int = 0
    private var lastTuckTimestamp: Date = .distantPast
    private var autoHideGraceUntil: Date = .distantPast

    public init() {
        startAutoHideMonitor()
        startOutsideDomainPopoverDismissMonitors()
        startScreenParametersObserver()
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
            if cursorOptics.cursorCanvasPoint != nil { cursorOptics.cursorCanvasPoint = nil }
            return
        }
        if let pt, let prev = cursorOptics.cursorCanvasPoint {
            if hypot(pt.x - prev.x, pt.y - prev.y) < 2.5 { return }
        }
        cursorOptics.cursorCanvasPoint = pt
    }

    public func invalidateTimers() {
        digitRollTask?.cancel()
        chartRevealTask?.cancel()
        heroUnblurTask?.cancel()
        celebrationCleanupTask?.cancel()
        ignitionCleanupTask?.cancel()
        rowHoverClearTask?.cancel()
        railHoverClearTask?.cancel()
        transientDetailDismissTask?.cancel()
        edgeHandleHoverTask?.cancel()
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
        if let screenObs = screenParametersObserver {
            NotificationCenter.default.removeObserver(screenObs)
            screenParametersObserver = nil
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

    public func dropTemporaryDesktopPinElevationIfNeeded() {
        guard isTemporarilyRaisedAboveWindows else { return }
        isTemporarilyRaisedAboveWindows = false
        if let store, store.preferences.windowPinMode == .desktopPinned {
            panel?.applyPinMode(.desktopPinned, temporarilyRaisedForSummon: false)
        }
    }

    private func startScreenParametersObserver() {
        screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.disableWindowStatePersistence else { return }
                let mirrored = CGDisplayIsInMirrorSet(CGMainDisplayID()) != 0
                self.store?.updateScreenMirroringState(mirrored)
                self.reconcileWindowWithinConnectedScreens()
            }
        }
    }

    private func startOutsideDomainPopoverDismissMonitors() {
        globalMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.disableWindowStatePersistence else { return }
                self.dropTemporaryDesktopPinElevationIfNeeded()
                guard let store = self.store, store.isShowingDomainPopover else {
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
                self.dropTemporaryDesktopPinElevationIfNeeded()
                self.dismissDomainPopoverAnimated()
            }
        }
    }

    public var currentMainIslandWidth: CGFloat {
        guard let store else { return Self.expandedWidth }
        return store.isExpanded ? Self.expandedWidth : Self.collapsedWidth
    }

    public var currentMainIslandHeight: CGFloat {
        guard let store else { return 656 }
        return store.isExpanded ? 656 : 564
    }

    public func resetRevisionDraft(from store: CCFDataStore) {
        draftVenueAbbr = store.prefilledRevisionVenue
        draftDomain = store.prefilledRevisionDomain
        draftRank = store.prefilledRevisionRank
        draftEventDate = store.prefilledEventDate ?? Date()
        draftManuscriptID = ""
        draftReviewScores = ""
        draftNotes = ""

        if let editMetaID = store.editingExistingWorkMetadataID,
           let work = store.researchWorks.first(where: { $0.id == editMetaID }) {
            draftWorkMode = 2
            draftSelectedWorkID = work.id
            draftPaperTitle = work.title
            draftVenueAbbr = work.currentVenueAbbr
            draftDomain = work.domain
            draftRank = work.currentRank
            draftHasNextDeadline = (work.nextDeadline != nil)
            draftDeadlineDate = work.nextDeadline
                ?? (Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date())
        } else if let editWorkID = store.editingWorkIDForNewEvent,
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

    /// 当从 58pt 窄胶囊展开为 332pt 完整侧栏时，校验并修正屏幕边界，防止在右侧边缘或多屏拼接缝处溢出屏幕外
    public func ensureExpandedIslandWithinScreenBounds(onScreen explicitScreen: NSScreen? = nil) {
        guard let panel, let screen = explicitScreen ?? activeScreen() else { return }
        if let side = store?.preferences.edgeDockSide, side != .none {
            snapToEdge(side, onScreen: screen, animated: true, showFeedback: false)
            return
        }
        let targetSnap = Self.monitorSnapshot(for: screen)
        let resolved = MultiMonitorPlacementEngine.computeSafeWindowOriginAppKit(
            currentWindowOrigin: panel.frame.origin,
            previousScreen: targetSnap,
            targetScreen: targetSnap,
            canvasSize: FloatingGlassPanel.canvasSize,
            horizontalPad: Self.horizontalPad,
            dockedEdgeGap: Self.dockedEdgeGap,
            islandWidth: currentMainIslandWidth,
            islandHeight: currentMainIslandHeight,
            hasOpenDetailCard: store?.inspectedItem != nil,
            edgeDockSide: .none,
            currentFlipDetailToLeft: flipDetailToLeft
        )
        flipDetailToLeft = resolved.flipDetailToLeft
        panel.setFrameOrigin(resolved.origin)
        panel.contentView?.layoutSubtreeIfNeeded()
        saveWindowState(origin: resolved.origin)
    }

    // MARK: - Exact Multi-Monitor Screen Geometry of Visible Main Glass Island

    public static func screenIdentifier(for screen: NSScreen) -> String {
        if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return "display-\(num.uint32Value)"
        }
        let f = screen.frame
        return "display-\(Int(f.minX))-\(Int(f.minY))-\(Int(f.width))x\(Int(f.height))"
    }

    public static func monitorSnapshot(for screen: NSScreen) -> MonitorBoundsSnapshot {
        MonitorBoundsSnapshot(
            id: screenIdentifier(for: screen),
            fullFrame: screen.frame,
            visibleFrame: screen.visibleFrame
        )
    }

    public static func connectedMonitorPairs() -> [(screen: NSScreen, snapshot: MonitorBoundsSnapshot)] {
        NSScreen.screens.map { ($0, monitorSnapshot(for: $0)) }
    }

    /// 精确解析全局坐标点所属显示器（彻底修复 macOS 顶部菜单栏 y == screen.frame.maxY 时 CGRect.contains 返回 false 的多屏盲区）
    public static func resolveScreen(forGlobalPoint point: NSPoint) -> NSScreen? {
        let pairs = connectedMonitorPairs()
        guard let matched = MultiMonitorPlacementEngine.resolveScreen(
            forPoint: point,
            in: pairs.map(\.snapshot),
            preferTopEdgeOwnerOnTie: true
        ) else {
            return NSScreen.main ?? NSScreen.screens.first
        }
        return pairs.first(where: { $0.snapshot.id == matched.id })?.screen
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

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

    public func visibleMainIslandScreenRect(
        forWindowOrigin origin: NSPoint? = nil,
        flipLeft: Bool? = nil,
        tucked: Bool? = nil
    ) -> CGRect {
        let winOrigin = origin ?? panel?.frame.origin ?? .zero
        return MultiMonitorPlacementEngine.visibleMainIslandRectAppKit(
            windowOrigin: winOrigin,
            canvasSize: FloatingGlassPanel.canvasSize,
            horizontalPad: Self.horizontalPad,
            islandWidth: currentMainIslandWidth,
            islandHeight: currentMainIslandHeight,
            flipDetailToLeft: flipLeft ?? flipDetailToLeft,
            isEdgeTucked: tucked ?? isEdgeTucked
        )
    }

    /// 始终以【真正可见的毛玻璃主岛】（而非 676×690 透明外框！）定位当前所属屏幕，修复窄胶囊跨显示器拼接缝拖拽被磁吸拉回的 Bug
    public func activeScreen(for windowFrame: NSRect? = nil) -> NSScreen? {
        let pairs = Self.connectedMonitorPairs()
        guard !pairs.isEmpty else { return nil }
        let origin = windowFrame?.origin ?? panel?.frame.origin ?? .zero
        let islandRect = visibleMainIslandScreenRect(forWindowOrigin: origin)
        if let matched = MultiMonitorPlacementEngine.resolveScreen(
            forVisibleIsland: islandRect,
            in: pairs.map(\.snapshot)
        ), let found = pairs.first(where: { $0.snapshot.id == matched.id })?.screen {
            return found
        }
        return panel?.screen ?? NSScreen.main ?? pairs.first?.screen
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

    public func grantSummonAutoHideGrace(seconds: TimeInterval = 3.2) {
        autoHideGraceUntil = Date().addingTimeInterval(seconds)
        cursorOutsideTicks = 0
    }

    public func snapToEdge(
        _ side: EdgeDockSide,
        onScreen explicitScreen: NSScreen? = nil,
        animated: Bool = true,
        showFeedback: Bool = true
    ) {
        guard let panel, let screen = explicitScreen ?? activeScreen() else { return }
        let prevScreen = activeScreen().map(Self.monitorSnapshot(for:))
        let targetSnap = Self.monitorSnapshot(for: screen)
        isEdgeTucked = false
        edgePeekAnticipation = false
        isHoveringEdgeHandle = false
        cursorOutsideTicks = 0

        if side == .none {
            store?.preferences.edgeDockSide = .none
            saveWindowState(origin: panel.frame.origin)
            return
        }

        let resolved = MultiMonitorPlacementEngine.computeSafeWindowOriginAppKit(
            currentWindowOrigin: panel.frame.origin,
            previousScreen: prevScreen,
            targetScreen: targetSnap,
            canvasSize: FloatingGlassPanel.canvasSize,
            horizontalPad: Self.horizontalPad,
            dockedEdgeGap: Self.dockedEdgeGap,
            islandWidth: currentMainIslandWidth,
            islandHeight: currentMainIslandHeight,
            hasOpenDetailCard: store?.inspectedItem != nil,
            edgeDockSide: side,
            currentFlipDetailToLeft: flipDetailToLeft
        )
        flipDetailToLeft = resolved.flipDetailToLeft
        let targetOrigin = resolved.origin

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
        panel.contentView?.layoutSubtreeIfNeeded()

        saveWindowState(origin: targetOrigin)
        if showFeedback {
            HapticEngine.alignmentClick()
            store?.showToast(side == .left ? "⇤ 已吸附到屏幕左侧边缘" : "⇥ 已吸附到屏幕右侧边缘")
        }
    }

    public func snapToNearestEdgeAndTuck(onScreen explicitScreen: NSScreen? = nil) {
        guard let panel, let screen = explicitScreen ?? activeScreen() else { return }
        var side = store?.preferences.edgeDockSide ?? .none
        if side == .none {
            let range = mainIslandScreenRangeX(forWindowMinX: panel.frame.minX)
            let center = (range.minX + range.maxX) * 0.5
            side = (center <= screen.visibleFrame.midX) ? .left : .right
            store?.preferences.edgeDockSide = side
        }
        tuckToDockedEdge(side: side, onScreen: screen)
    }

    public func tuckToDockedEdge(side explicitSide: EdgeDockSide? = nil, onScreen explicitScreen: NSScreen? = nil) {
        guard let panel, let screen = explicitScreen ?? activeScreen() else { return }
        panel.resetDragStateIfNeeded()
        let side = explicitSide ?? store?.preferences.edgeDockSide ?? .left
        guard side != .none else {
            snapToNearestEdgeAndTuck(onScreen: screen)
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
        let maxOriginY = vis.maxY - Self.dockedEdgeGap + 14 - Self.canvasHeight
        let minOriginY = vis.minY + Self.dockedEdgeGap + currentMainIslandHeight + 14 - Self.canvasHeight
        let clampedY = minOriginY > maxOriginY
            ? maxOriginY
            : min(max(minOriginY, panel.frame.origin.y), maxOriginY)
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

    public func untuckFromEdge(fromHover: Bool = false, onScreen explicitScreen: NSScreen? = nil) {
        guard isEdgeTucked else { return }
        if fromHover && Date().timeIntervalSince(lastTuckTimestamp) < 0.45 {
            return
        }
        let side = store?.preferences.edgeDockSide ?? (flipDetailToLeft ? .right : .left)
        cursorOutsideTicks = 0
        edgePeekAnticipation = false
        isHoveringEdgeHandle = false
        if !fromHover {
            grantSummonAutoHideGrace()
        }
        HapticEngine.alignmentClick()
        withAnimation(GlassTheme.quintOutAnimation) {
            isEdgeTucked = false
        }
        snapToEdge(side == .none ? .left : side, onScreen: explicitScreen, animated: true, showFeedback: false)
    }

    // MARK: - Multi-Monitor Aware Complete Hide, Cross-Screen Summon & Hot-Plug Recovery

    public func hideCompletelyToMenuBar() {
        panel?.resetDragStateIfNeeded()
        isTemporarilyRaisedAboveWindows = false
        isPanelVisibleForMotion = false
        cursorCanvasPoint = nil
        store?.pinnedItem = nil
        store?.hoveredItem = nil
        store?.isShowingDomainPopover = false
        panel?.orderOut(nil)
    }

    public func summonDecision(forTargetScreen explicitScreen: NSScreen? = nil) -> MenuBarSummonAction? {
        guard let panel,
              let targetScreen = explicitScreen
                ?? Self.resolveScreen(forGlobalPoint: NSEvent.mouseLocation)
                ?? NSScreen.main
                ?? NSScreen.screens.first else {
            return nil
        }
        let targetSnap = Self.monitorSnapshot(for: targetScreen)
        let pinMode = store?.preferences.windowPinMode ?? .alwaysOnTop
        return MultiMonitorPlacementEngine.decideSummonOrHide(
            isPanelVisible: panel.isVisible,
            isEdgeTucked: isEdgeTucked,
            pinMode: pinMode,
            isTemporarilyRaisedAboveWindows: isTemporarilyRaisedAboveWindows,
            currentIslandRect: visibleMainIslandScreenRect(),
            targetScreen: targetSnap
        )
    }

    public func showPanelFromMenuBarOrHotkey(
        onScreen explicitScreen: NSScreen? = nil,
        flashLocatorPulse: Bool = true
    ) {
        guard let panel else { return }
        let targetScreen = explicitScreen
            ?? Self.resolveScreen(forGlobalPoint: NSEvent.mouseLocation)
            ?? NSScreen.main
            ?? NSScreen.screens.first

        isPanelVisibleForMotion = true
        grantSummonAutoHideGrace()

        let pinMode = store?.preferences.windowPinMode ?? .alwaysOnTop
        let wasVisibleBefore = panel.isVisible && !isEdgeTucked
        var didRelocateOrRaise = !wasVisibleBefore

        if let targetScreen {
            let prevScreen = activeScreen().map(Self.monitorSnapshot(for:))
            let targetSnap = Self.monitorSnapshot(for: targetScreen)
            let curIsland = visibleMainIslandScreenRect()
            let clearlyOnTarget = !isEdgeTucked && MultiMonitorPlacementEngine.isIslandClearlyVisible(
                islandRect: curIsland,
                on: targetSnap
            )

            if isEdgeTucked {
                edgePeekAnticipation = false
                isHoveringEdgeHandle = false
                withAnimation(GlassTheme.quintOutAnimation) {
                    isEdgeTucked = false
                }
            }

            if !clearlyOnTarget {
                didRelocateOrRaise = true
                let dockSide = store?.preferences.edgeDockSide ?? .none
                let resolved = MultiMonitorPlacementEngine.computeSafeWindowOriginAppKit(
                    currentWindowOrigin: panel.frame.origin,
                    previousScreen: prevScreen,
                    targetScreen: targetSnap,
                    canvasSize: FloatingGlassPanel.canvasSize,
                    horizontalPad: Self.horizontalPad,
                    dockedEdgeGap: Self.dockedEdgeGap,
                    islandWidth: currentMainIslandWidth,
                    islandHeight: currentMainIslandHeight,
                    hasOpenDetailCard: store?.inspectedItem != nil,
                    edgeDockSide: dockSide,
                    currentFlipDetailToLeft: flipDetailToLeft
                )
                flipDetailToLeft = resolved.flipDetailToLeft
                panel.setFrameOrigin(resolved.origin)
                panel.contentView?.layoutSubtreeIfNeeded()
                saveWindowState(origin: resolved.origin)
            }
        } else if isEdgeTucked {
            untuckFromEdge()
        }

        if pinMode == .desktopPinned {
            if !isTemporarilyRaisedAboveWindows {
                didRelocateOrRaise = true
            }
            isTemporarilyRaisedAboveWindows = true
            panel.applyPinMode(.desktopPinned, temporarilyRaisedForSummon: true)
        } else {
            isTemporarilyRaisedAboveWindows = false
            panel.applyPinMode(pinMode, temporarilyRaisedForSummon: false)
        }
        panel.orderFrontRegardless()

        if flashLocatorPulse && didRelocateOrRaise && !disableWindowStatePersistence {
            triggerSprintIgnition(isAllClear: true)
        }
    }

    public func toggleVisibilityFromShortcutOrMenuBar(onScreen explicitScreen: NSScreen? = nil) {
        guard let panel else { return }
        let targetScreen = explicitScreen
            ?? Self.resolveScreen(forGlobalPoint: NSEvent.mouseLocation)
            ?? NSScreen.main
            ?? NSScreen.screens.first

        if let targetScreen,
           let decision = summonDecision(forTargetScreen: targetScreen) {
            switch decision {
            case .hideToMenuBar:
                hideCompletelyToMenuBar()
            case .summonToScreen:
                showPanelFromMenuBarOrHotkey(onScreen: targetScreen)
            }
            return
        }

        if !panel.isVisible || isEdgeTucked {
            showPanelFromMenuBarOrHotkey(onScreen: targetScreen)
        } else {
            hideCompletelyToMenuBar()
        }
    }

    /// 显示器插拔、分辨率/排列变更或启动恢复时的坐标自愈：确保可见主岛 100% 落在有效屏幕工作区内，绝不悬空于已拔出的外接屏坐标
    public func reconcileWindowWithinConnectedScreens() {
        guard let panel, let resolvedScreen = activeScreen() else { return }
        let snap = Self.monitorSnapshot(for: resolvedScreen)

        if isEdgeTucked {
            let side = store?.preferences.edgeDockSide ?? (flipDetailToLeft ? .right : .left)
            tuckToDockedEdge(side: side == .none ? .left : side, onScreen: resolvedScreen)
            return
        }

        let dockSide = store?.preferences.edgeDockSide ?? .none
        if dockSide != .none {
            snapToEdge(dockSide, onScreen: resolvedScreen, animated: false, showFeedback: false)
            return
        }

        let curIsland = visibleMainIslandScreenRect()
        if !MultiMonitorPlacementEngine.isIslandClearlyVisible(islandRect: curIsland, on: snap, minimumFraction: 0.92) {
            let fixed = MultiMonitorPlacementEngine.computeSafeWindowOriginAppKit(
                currentWindowOrigin: panel.frame.origin,
                previousScreen: nil,
                targetScreen: snap,
                canvasSize: FloatingGlassPanel.canvasSize,
                horizontalPad: Self.horizontalPad,
                dockedEdgeGap: Self.dockedEdgeGap,
                islandWidth: currentMainIslandWidth,
                islandHeight: currentMainIslandHeight,
                hasOpenDetailCard: store?.inspectedItem != nil,
                edgeDockSide: .none,
                currentFlipDetailToLeft: flipDetailToLeft
            )
            flipDetailToLeft = fixed.flipDetailToLeft
            panel.setFrameOrigin(fixed.origin)
            panel.contentView?.layoutSubtreeIfNeeded()
            saveWindowState(origin: fixed.origin)
        }
    }

    public func restoreSavedPositionOnLaunch() {
        if UserDefaults.standard.object(forKey: "paperpulse.win.flipLeft") != nil {
            flipDetailToLeft = UserDefaults.standard.bool(forKey: "paperpulse.win.flipLeft")
        } else {
            flipDetailToLeft = UserDefaults.standard.bool(forKey: "ccfglass.win.flipLeft")
        }
        reconcileWindowWithinConnectedScreens()
    }

    public func saveWindowState(origin: NSPoint) {
        guard !disableWindowStatePersistence else { return }
        UserDefaults.standard.set(Double(origin.x), forKey: "paperpulse.win.x")
        UserDefaults.standard.set(Double(origin.y), forKey: "paperpulse.win.y")
        UserDefaults.standard.set(flipDetailToLeft, forKey: "paperpulse.win.flipLeft")
        UserDefaults.standard.set(true, forKey: "paperpulse.win.hasSavedOrigin")
    }

    // MARK: - Anti-Jitter Hover Handoff & 3-Stage Detail Card Choreography

    /// 零抖动列表/月历行悬停进入：立即接管上一行的 `hoveredRowID`（不经由 `nil` 闪断），且对已展开的详情卡保持原位平滑刷新
    public func handleRowHoverChanged(
        inside: Bool,
        rowKey: String,
        item: TrackedDisplayItem?,
        horizonDays: Double?,
        in store: CCFDataStore
    ) {
        if inside {
            rowHoverClearTask?.cancel()
            transientDetailDismissTask?.cancel()

            let wasDetailCardVisible = (store.inspectedItem != nil)
            if hoveredRowID != rowKey || hoveredRowHorizonDays != horizonDays {
                withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.18)) {
                    hoveredRowID = rowKey
                    hoveredRowHorizonDays = horizonDays
                }
            }
            if let item, store.hoveredItem?.id != item.id {
                store.hoveredItem = item
                if store.pinnedItem == nil {
                    triggerDetailChoreography(
                        for: item.id,
                        wasCardAlreadyVisible: wasDetailCardVisible
                    )
                }
            }
        } else {
            guard hoveredRowID == rowKey else { return }
            rowHoverClearTask?.cancel()
            let graceNs = UInt64(HoverTransitionPolicy.rowHandoffGraceMilliseconds) * 1_000_000
            rowHoverClearTask = Task { @MainActor [weak self, weak store] in
                try? await Task.sleep(nanoseconds: graceNs)
                guard !Task.isCancelled, let self else { return }
                if HoverTransitionPolicy.shouldClearHoveredKeyAfterGrace(
                    currentHoveredKey: self.hoveredRowID,
                    exitedKey: rowKey
                ) {
                    withAnimation(.easeOut(duration: 0.14)) {
                        self.hoveredRowID = nil
                        self.hoveredRowHorizonDays = nil
                    }
                    if let store {
                        self.scheduleTransientDetailDismissCheck(in: store)
                    }
                }
            }
        }
    }

    public func handleCursorInsideDetailCardChanged(_ inside: Bool, in store: CCFDataStore) {
        isCursorInsideDetailCard = inside
        if inside {
            transientDetailDismissTask?.cancel()
        } else {
            scheduleTransientDetailDismissCheck(in: store)
        }
    }

    private func scheduleTransientDetailDismissCheck(in store: CCFDataStore) {
        transientDetailDismissTask?.cancel()
        guard store.pinnedItem == nil else { return }
        let delayNs = UInt64(HoverTransitionPolicy.transientDetailDismissMilliseconds) * 1_000_000
        transientDetailDismissTask = Task { @MainActor [weak self, weak store] in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled, let self, let store else { return }
            if HoverTransitionPolicy.shouldDismissTransientDetail(
                hasPinnedItem: store.pinnedItem != nil,
                currentHoveredRowID: self.hoveredRowID,
                isCursorInsideDetailCard: self.isCursorInsideDetailCard
            ) {
                self.activeChoreographedItemID = nil
                withAnimation(.easeOut(duration: 0.16)) {
                    store.hoveredItem = nil
                }
            }
        }
    }

    /// 窄胶囊图标平滑悬停交接（跨越 9pt 图标间距时悬浮气泡平滑纵移，绝不闪烁重建）
    public func handleRailHoverChanged(inside: Bool, key: String) {
        if inside {
            railHoverClearTask?.cancel()
            if hoveredRailKey != key {
                withAnimation(.easeOut(duration: 0.16)) {
                    hoveredRailKey = key
                }
            }
        } else if hoveredRailKey == key {
            railHoverClearTask?.cancel()
            railHoverClearTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 60_000_000)
                guard !Task.isCancelled, let self, self.hoveredRailKey == key else { return }
                withAnimation(.easeOut(duration: 0.14)) {
                    self.hoveredRailKey = nil
                }
            }
        }
    }

    public func handleEdgePeekHoverChanged(_ inside: Bool) {
        isHoveringEdgeHandle = inside
        edgeHandleHoverTask?.cancel()
        if inside {
            edgeHandleHoverTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard !Task.isCancelled, let self, self.isHoveringEdgeHandle else { return }
                self.untuckFromEdge(fromHover: true)
            }
        }
    }

    public func triggerDetailChoreography(for itemID: String, wasCardAlreadyVisible: Bool = false) {
        let canAnimate = isDynamicEffectsEnabled && !disableDetailAnimationForSnapshots && !GlassTheme.useInWindowPreviewMaterial
        let decision = HoverTransitionPolicy.decideDetailChoreography(
            previousChoreographedItemID: activeChoreographedItemID,
            newItemID: itemID,
            wasDetailCardVisible: wasCardAlreadyVisible,
            dynamicEffectsEnabled: canAnimate
        )

        if !canAnimate {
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
        heroUnblurTask?.cancel()
        chartRevealTask?.cancel()

        if decision.shouldGlideChartInPlace {
            // Detail Card island is ALREADY open: keep card frame & hero numerals 100% rock-steady (zero opacity/offset/blur bounce!)
            detailStage1CardSettled = true
            detailStage2HeroUnblurred = true
            detailHeroDigitProgress = 1.0
            detailStage3ChartTrim = 0.46
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.22)) {
                detailStage3ChartTrim = 1.0
            }
            return
        }

        detailStage1CardSettled = false
        detailStage2HeroUnblurred = false
        detailStage3ChartTrim = 0.0
        detailHeroDigitProgress = 0.12

        withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.26)) {
            detailStage1CardSettled = true
        }

        // Smooth 60fps Ease-Out-Expo rolling odometer for primary countdown digits on initial card entrance
        digitRollTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 35_000_000)
            guard !Task.isCancelled, let self, self.activeChoreographedItemID == itemID else { return }
            let start = ProcessInfo.processInfo.systemUptime
            let dur = 0.26
            while !Task.isCancelled {
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                let t = min(1.0, max(0.0, elapsed / dur))
                self.detailHeroDigitProgress = MotionEffectsMath.easeOutExpo(t)
                if t >= 1.0 { break }
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
            self.detailHeroDigitProgress = 1.0
        }

        heroUnblurTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 45_000_000)
            guard !Task.isCancelled, let self, self.activeChoreographedItemID == itemID else { return }
            withAnimation(.easeOut(duration: 0.20)) {
                self.detailStage2HeroUnblurred = true
            }
        }

        chartRevealTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled, let self, self.activeChoreographedItemID == itemID else { return }
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.42)) {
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
                let handleTop = panel.frame.maxY - 160
                let handleBottom = handleTop - 132
                let zone = MultiMonitorPlacementEngine.evaluateTuckedEdgeCursorZone(
                    cursor: mouse,
                    dockedScreenVisibleFrame: vis,
                    side: side,
                    flipDetailToLeft: flipDetailToLeft,
                    handleVerticalRange: min(handleBottom, handleTop)...max(handleBottom, handleTop)
                )
                if edgePeekAnticipation != zone.shouldAnticipate {
                    withAnimation(.easeOut(duration: 0.16)) {
                        edgePeekAnticipation = zone.shouldAnticipate
                    }
                }
                if zone.shouldUntuck {
                    untuckFromEdge(fromHover: true)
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
        if insideAnyIsland {
            autoHideGraceUntil = .distantPast
        } else if cursorCanvasPoint != nil && fixedMotionSnapshotPhase == nil {
            cursorCanvasPoint = nil
        }

        guard !panel.isActivelyDraggingWindow,
              Date() >= autoHideGraceUntil,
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
            let savedFlip = UserDefaults.standard.object(forKey: "\(prefix).flipLeft") != nil
                ? UserDefaults.standard.bool(forKey: "\(prefix).flipLeft")
                : false
            let islandRect = MultiMonitorPlacementEngine.visibleMainIslandRectAppKit(
                windowOrigin: CGPoint(x: sx, y: sy),
                canvasSize: Self.canvasSize,
                horizontalPad: PanelInteractionState.horizontalPad,
                islandWidth: PanelInteractionState.expandedWidth,
                islandHeight: 656,
                flipDetailToLeft: savedFlip,
                isEdgeTucked: false
            )
            let pairs = PanelInteractionState.connectedMonitorPairs()
            if let matched = MultiMonitorPlacementEngine.resolveScreen(forVisibleIsland: islandRect, in: pairs.map(\.snapshot)),
               MultiMonitorPlacementEngine.isIslandClearlyVisible(islandRect: islandRect, on: matched, minimumFraction: 0.80) {
                defaultOrigin = NSPoint(x: sx, y: sy)
            } else {
                defaultOrigin = NSPoint(
                    x: primaryFrame.minX + 18 - PanelInteractionState.horizontalPad,
                    y: primaryFrame.maxY - Self.canvasSize.height - 10
                )
            }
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

    public func applyPinMode(_ mode: WindowPinMode, temporarilyRaisedForSummon: Bool = false) {
        switch mode {
        case .alwaysOnTop:
            self.level = .floating
            self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            self.orderFrontRegardless()
        case .desktopPinned:
            if temporarilyRaisedForSummon {
                self.level = .floating
                self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            } else {
                let desktopIconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
                self.level = NSWindow.Level(rawValue: desktopIconLevel + 1)
                self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            }
            self.orderFrontRegardless()
        case .hotkeyOverlay:
            self.level = .floating
            self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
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
            if let store = interactionState?.store {
                let editingText = isTextEditableControl(self.firstResponder as? NSView)
                let cleanMods = event.modifierFlags.intersection([.command, .option, .control, .shift])

                // ⌘Z triggers Instant Undo Snapshot restore when not editing a text field
                if event.keyCode == 6 && cleanMods == [.command] && !editingText && store.canUndoDelete {
                    HapticEngine.alignmentClick()
                    withAnimation(GlassTheme.quintOutAnimation) {
                        _ = store.undoLastDelete()
                    }
                    return
                }

                // ↑ (126) / ↓ (125) step through visible list or calendar agenda items and update the floating Detail Card
                if (event.keyCode == 125 || event.keyCode == 126),
                   store.isExpanded,
                   !store.isShowingAddRevision,
                   !store.isShowingSettings,
                   !QuickCommandParser.isCommandInput(store.searchText) {
                    let delta = (event.keyCode == 125) ? 1 : -1
                    let subTab = interactionState?.journalSubTab ?? 0
                    let wasCardVisible = (store.inspectedItem != nil)
                    HapticEngine.subtleTick()
                    if let nextItem = store.moveKeyboardSelection(delta: delta, journalSubTab: subTab) {
                        interactionState?.triggerDetailChoreography(
                            for: nextItem.id,
                            wasCardAlreadyVisible: wasCardVisible
                        )
                    }
                    return
                }

                // Return/Enter (36 / 76) opens inspected CFP/Website when focus is not inside an editable text field
                if (event.keyCode == 36 || event.keyCode == 76),
                   !editingText,
                   store.isExpanded,
                   !store.isShowingAddRevision,
                   !store.isShowingSettings,
                   let active = store.inspectedItem,
                   let url = URL(string: active.cfpLink ?? active.link) {
                    NSWorkspace.shared.open(url)
                    return
                }
            }

            // Esc (keyCode 53) closes overlays / drawers / search / detail card step-by-step before hiding panel
            if event.keyCode == 53, let store = interactionState?.store {
                if store.isShowingAddRevision {
                    withAnimation(GlassTheme.quintOutAnimation) {
                        store.isShowingAddRevision = false
                        store.editingWorkIDForNewEvent = nil
                        store.editingExistingWorkMetadataID = nil
                    }
                    return
                } else if store.isShowingSettings {
                    withAnimation(GlassTheme.quintOutAnimation) {
                        store.isShowingSettings = false
                    }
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
