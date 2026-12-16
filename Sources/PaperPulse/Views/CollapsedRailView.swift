import SwiftUI
import PaperPulseCore

public struct CollapsedRailView: View {
    @ObservedObject public var store: CCFDataStore
    @ObservedObject public var interactionState: PanelInteractionState

    public init(store: CCFDataStore, interactionState: PanelInteractionState) {
        self.store = store
        self.interactionState = interactionState
    }

    public var body: some View {
        let onRight = interactionState.flipDetailToLeft
        let hasSprint = store.activeSprint != nil

        HStack(alignment: .top, spacing: 10) {
            if onRight {
                railTooltipOverlay
            }

            ZStack(alignment: onRight ? .leading : .trailing) {
                GlassIslandContainer(
                    cornerRadius: 28,
                    darkness: store.preferences.glassDarkness,
                    accentRimColor: hasSprint ? GlassTheme.lockAmber : GlassTheme.emerald
                ) {
                    VStack(spacing: 9) {
                        // Top Frosted Grab Pill Indicator
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(0.28))
                            .frame(width: 20, height: 3.5)
                            .padding(.top, 9)
                            .help("按住面板任意位置拖拽移动，拖至屏幕左右边缘自动磁吸")

                        // V2 Ambient Micro-Telemetry Ring Gauge (glanceable countdown without expanding!)
                        ambientTelemetryRing
                            .padding(.bottom, 2)

                        // Quick Search / Command Bar Trigger
                        railIconButton(
                            key: "search",
                            symbol: "terminal",
                            isActive: false,
                            hasDot: false,
                            dotColor: GlassTheme.emerald
                        ) {
                            withAnimation(GlassTheme.quintOutAnimation) {
                                store.isExpanded = true
                            }
                            interactionState.ensureExpandedIslandWithinScreenBounds()
                            interactionState.focusWindowForTextInput(requestSearchBarFocus: true)
                        }

                        // 5 Core Sections
                        ForEach(SidebarSection.allCases) { section in
                            let badge = badgeCount(for: section)
                            let urgent = section == .overview && store.urgentBadgeCount > 0
                            railIconButton(
                                key: section.rawValue,
                                symbol: section.symbolName,
                                isActive: !store.isShowingCalendarView && store.activeSection == section,
                                hasDot: badge > 0,
                                dotColor: urgent ? GlassTheme.urgentCoral : GlassTheme.emerald
                            ) {
                                HapticEngine.subtleTick()
                                store.isShowingCalendarView = false
                                store.activeSection = section
                                store.expandedSections.insert(section)
                                withAnimation(GlassTheme.quintOutAnimation) {
                                    store.isExpanded = true
                                }
                                interactionState.ensureExpandedIslandWithinScreenBounds()
                            }
                        }

                        // Academic Pulse Calendar Quick Trigger (Watched Venues + Personal Submissions)
                        railIconButton(
                            key: "calendar",
                            symbol: "calendar",
                            isActive: store.isShowingCalendarView,
                            hasDot: !store.researchWorks.isEmpty || !store.preferences.watchedVenueKeys.isEmpty,
                            dotColor: GlassTheme.rankCCyan
                        ) {
                            HapticEngine.subtleTick()
                            withAnimation(GlassTheme.quintOutAnimation) {
                                store.openCalendarView()
                            }
                            interactionState.ensureExpandedIslandWithinScreenBounds()
                        }

                        Spacer(minLength: 10)

                        // Tuck to Screen-Edge Tab Button
                        railIconButton(
                            key: "tuck",
                            symbol: onRight ? "arrow.right.to.line" : "arrow.left.to.line",
                            isActive: store.preferences.edgeDockSide != .none,
                            hasDot: false,
                            dotColor: GlassTheme.emerald
                        ) {
                            interactionState.snapToNearestEdgeAndTuck()
                        }

                        // Hide Completely to Menu Bar Button
                        railIconButton(
                            key: "hide",
                            symbol: "eye.slash",
                            isActive: false,
                            hasDot: false,
                            dotColor: GlassTheme.emerald
                        ) {
                            interactionState.hideCompletelyToMenuBar()
                        }

                        // Settings Button
                        railIconButton(
                            key: "settings",
                            symbol: "gearshape",
                            isActive: store.isShowingSettings,
                            hasDot: false,
                            dotColor: GlassTheme.emerald
                        ) {
                            store.isShowingSettings = true
                            withAnimation(GlassTheme.quintOutAnimation) {
                                store.isExpanded = true
                            }
                            interactionState.ensureExpandedIslandWithinScreenBounds()
                        }
                        .padding(.bottom, 12)
                    }
                    .frame(width: 58, height: 564)
                    .overlay(alignment: onRight ? .trailing : .leading) {
                        if interactionState.previewSnapSide != .none {
                            Capsule()
                                .fill(GlassTheme.emerald)
                                .frame(width: 3.5, height: 160)
                                .shadow(color: GlassTheme.emerald, radius: 8)
                                .padding(.horizontal, 1.5)
                        }
                    }
                }

                // Protruding Expand Nub (automatically mirrors "<" when on right side of screen)
                Button {
                    HapticEngine.alignmentClick()
                    withAnimation(GlassTheme.quintOutAnimation) {
                        store.isExpanded = true
                    }
                    interactionState.ensureExpandedIslandWithinScreenBounds()
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.white.opacity(0.92))
                            .frame(width: 16, height: 22)
                            .shadow(color: .black.opacity(0.22), radius: 3, x: 0, y: 1)
                        Image(systemName: onRight ? "chevron.left" : "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.black.opacity(0.84))
                    }
                }
                .buttonStyle(.plain)
                .offset(x: onRight ? -8 : 8, y: -206)
                .help("展开完整侧边栏")
            }

            if !onRight {
                railTooltipOverlay
            }
        }
    }

    // MARK: - Ambient Micro-Telemetry Countdown Ring

    @ViewBuilder
    private var ambientTelemetryRing: some View {
        if let targetItem = store.primaryAmbientTarget,
           let targetDate = targetItem.targetDate {
            let ring = DeadlineTimeEngine.ambientRingProgress(to: targetDate, from: store.now)
            let isSprint = store.activeSprint != nil
            let isUrgent = DeadlineTimeEngine.isUrgent(targetDate, from: store.now)
            let ringColor = isSprint ? GlassTheme.lockAmber : (isUrgent ? GlassTheme.urgentCoral : GlassTheme.emerald)

            Button {
                HapticEngine.subtleTick()
                store.pinnedItem = targetItem
                withAnimation(GlassTheme.quintOutAnimation) {
                    store.isExpanded = true
                }
                interactionState.ensureExpandedIslandWithinScreenBounds()
            } label: {
                VStack(spacing: 2.5) {
                    ZStack {
                        Circle()
                            .stroke(Color.white.opacity(0.11), lineWidth: 3.0)
                            .frame(width: 38, height: 38)

                        Circle()
                            .trim(from: 0, to: ring.progress)
                            .stroke(
                                ringColor,
                                style: StrokeStyle(lineWidth: 3.0, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .frame(width: 38, height: 38)
                            .shadow(color: ringColor.opacity(0.45), radius: 4)

                        // Glowing Orbital Tip Spark at Progress Leading Edge
                        let tipAngle = (ring.progress * 2.0 * .pi) - (.pi * 0.5)
                        Circle()
                            .fill(Color.white)
                            .frame(width: 4.5, height: 4.5)
                            .shadow(color: ringColor, radius: 5)
                            .offset(
                                x: CGFloat(cos(tipAngle)) * 19.0,
                                y: CGFloat(sin(tipAngle)) * 19.0
                            )

                        Text(ring.microText)
                            .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText(countsDown: true))
                            .foregroundStyle(GlassTheme.textPrimary)
                    }

                    Text(targetItem.abbr.prefix(6))
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(isSprint ? GlassTheme.lockAmber : GlassTheme.textSecondary)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)
            .onHover { inside in
                withAnimation(.easeOut(duration: 0.16)) {
                    interactionState.hoveredRailKey = inside ? "ring" : (interactionState.hoveredRailKey == "ring" ? nil : interactionState.hoveredRailKey)
                }
            }
        } else {
            LiveECGPulseBadgeView(
                store: store,
                interactionState: interactionState,
                size: 36,
                cornerRadius: 12
            )
        }
    }

    @ViewBuilder
    private func railIconButton(
        key: String,
        symbol: String,
        isActive: Bool,
        hasDot: Bool,
        dotColor: Color,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = interactionState.hoveredRailKey == key
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                ZStack {
                    if isActive || isHovered {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(
                                isActive
                                ? GlassTheme.emerald.opacity(0.18)
                                : Color.white.opacity(0.10)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(
                                        isActive
                                        ? GlassTheme.emerald.opacity(0.52)
                                        : Color.white.opacity(0.22),
                                        lineWidth: 0.9
                                    )
                            )
                    }
                    Image(systemName: symbol)
                        .font(.system(size: 13.5, weight: isActive ? .semibold : .medium))
                        .foregroundStyle(isActive ? GlassTheme.emerald : GlassTheme.textPrimary.opacity(isHovered ? 1.0 : 0.76))
                }
                .frame(width: 36, height: 34)
                .scaleEffect(isHovered ? 1.07 : 1.0)

                if hasDot {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 6.5, height: 6.5)
                        .overlay(Circle().stroke(Color.black.opacity(0.45), lineWidth: 1))
                        .offset(x: -2.5, y: 2.5)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tooltipInfo(for: key)?.title ?? key)
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.16)) {
                if inside {
                    interactionState.hoveredRailKey = key
                } else if interactionState.hoveredRailKey == key {
                    interactionState.hoveredRailKey = nil
                }
            }
        }
    }

    @ViewBuilder
    private var railTooltipOverlay: some View {
        if let key = interactionState.hoveredRailKey, let info = tooltipInfo(for: key) {
            GlassIslandContainer(
                cornerRadius: 11,
                darkness: min(0.64, store.preferences.glassDarkness + 0.15),
                trackHitRect: false
            ) {
                HStack(spacing: 7) {
                    Text(info.title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(GlassTheme.textPrimary)
                    if info.badge > 0 {
                        EmeraldCountBadge(count: info.badge, isUrgent: info.urgent)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 11)
                .padding(.vertical, 6.5)
            }
            .offset(y: info.yOffset)
            .transition(.opacity.combined(with: .scale(scale: 0.95)))
        }
    }

    private func badgeCount(for section: SidebarSection) -> Int {
        switch section {
        case .overview: return store.overviewItems.count
        case .notifications: return store.notificationItems.count + store.unreadDiffCount
        case .conferences: return store.conferenceItems.count
        case .journals: return store.specialIssueItems.count
        case .revisions: return store.personalRevisionItems.count
        }
    }

    private func tooltipInfo(for key: String) -> (title: String, badge: Int, urgent: Bool, yOffset: CGFloat)? {
        switch key {
        case "ring":
            if let t = store.primaryAmbientTarget, let d = t.targetDate {
                let prefix = store.activeSprint != nil ? "🔥 冲刺中：" : "最近重点："
                return ("\(prefix)\(t.abbr) · \(DeadlineTimeEngine.formatCompactCountdown(to: d, from: store.now))", 0, false, 30)
            }
            return nil
        case "search":
            return ("搜索或输入 + tpami r1 45d 速记 (⌘F)", 0, false, 94)
        case SidebarSection.overview.rawValue:
            return ("近期紧急 & 我的关注", store.overviewItems.count, store.urgentBadgeCount > 0, 138)
        case SidebarSection.notifications.rawValue:
            return ("录用放榜 & Rebuttal", store.notificationItems.count + store.unreadDiffCount, false, 182)
        case SidebarSection.conferences.rawValue:
            return ("CCF 会议截稿倒计时", store.conferenceItems.count, false, 226)
        case SidebarSection.journals.rawValue:
            return ("核心期刊 & 特刊征稿", store.specialIssueItems.count, false, 270)
        case SidebarSection.revisions.rawValue:
            return ("我的在投 & 返修节点", store.personalRevisionItems.count, false, 314)
        case "calendar":
            return ("学术脉搏日历（关注会议 & 投稿记录）", store.allWatchedAndPersonalTargets.count, false, 358)
        case "tuck":
            return ("吸附并缩回屏幕侧边", 0, false, 418)
        case "hide":
            return ("隐藏至顶部状态栏 (⌘⇧D)", 0, false, 462)
        case "settings":
            return ("偏好设置与贴边配置", 0, false, 506)
        default:
            return nil
        }
    }
}
