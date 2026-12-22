import SwiftUI
import AppKit
import UniformTypeIdentifiers
import PaperPulseCore

/// V2 右侧浮出毛玻璃详情卡：三段式微散焦落稳、柱线生长一笔绘制、Plan B 放榜无缝转投接力轨、冲刺舱开关与一键高清毛玻璃分享图
public struct FloatingDetailCardView: View {
    public let item: TrackedDisplayItem
    @ObservedObject public var store: CCFDataStore
    @ObservedObject public var interactionState: PanelInteractionState
    public var isStaticShareRender: Bool = false

    public init(
        item: TrackedDisplayItem,
        store: CCFDataStore,
        interactionState: PanelInteractionState,
        isStaticShareRender: Bool = false
    ) {
        self.item = item
        self.store = store
        self.interactionState = interactionState
        self.isStaticShareRender = isStaticShareRender
    }

    private var stage1Ready: Bool { isStaticShareRender || interactionState.detailStage1CardSettled }
    private var stage2Ready: Bool { isStaticShareRender || interactionState.detailStage2HeroUnblurred }
    private var chartTrim: CGFloat { isStaticShareRender ? 1.0 : interactionState.detailStage3ChartTrim }

    public var body: some View {
        let isSprinting = store.isSprinting(item)

        GlassIslandContainer(
            cornerRadius: 18,
            darkness: min(0.62, store.preferences.glassDarkness + 0.11),
            accentRimColor: isSprinting ? GlassTheme.lockAmber : GlassTheme.emerald,
            trackHitRect: !isStaticShareRender
        ) {
            VStack(alignment: .leading, spacing: 11) {
                cardHeader

                heroCountdownBlock
                    .blur(radius: stage2Ready ? 0 : 3.2)
                    .opacity(stage2Ready ? 1.0 : 0.42)

                if DeadlineTimeEngine.hasHardAbstractLockWarning(item, from: store.now) {
                    hardAbstractLockCallout
                }

                let collisions = isStaticShareRender ? [] : store.deadlineCollisions(for: item)
                if !collisions.isEmpty {
                    deadlineCollisionCallout(collisions)
                }

                if !item.stages.isEmpty {
                    lifecycleProgressTrack
                }

                if !item.acceptanceHistory.isEmpty {
                    acceptanceSparklineChart
                } else if let work = item.workProject {
                    workJourneyTimelineBlock(work)
                } else if item.category == .coreJournal || item.category == .specialIssueAndJF {
                    journalDetailsBlock
                } else if let rev = item.revisionTask {
                    revisionDetailsBlock(rev)
                }

                // V2 Plan B Resubmission Relay Strip ("放榜无缝转投接力窗")
                let relayInfo = store.relayRecommendations(for: item)
                if !relayInfo.relays.isEmpty {
                    resubmissionRelayStrip(anchorLabel: relayInfo.anchorLabel, relays: relayInfo.relays)
                }

                // Quick linkage from any Conference card to Personal Research Work Journey
                if !isStaticShareRender && (item.category == .conferenceSubmission || item.category == .specialIssueAndJF) {
                    Button {
                        HapticEngine.subtleTick()
                        store.openQuickAddRevision(for: item)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus.circle.fill")
                            Text(store.researchWorks.isEmpty ? "新建工作并投递此会议/特刊" : "投递 / 将已有工作转投至此")
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(GlassTheme.emerald)
                    }
                    .buttonStyle(.plain)
                }

                Divider()
                    .overlay(Color.white.opacity(0.10))

                if isStaticShareRender {
                    shareWatermarkFooter
                } else {
                    actionFooter
                }
            }
            .padding(15)
            .frame(width: 318)
        }
        .offset(x: stage1Ready ? 0 : (interactionState.flipDetailToLeft ? 12 : -12))
        .scaleEffect(stage1Ready ? 1.0 : 0.965, anchor: interactionState.flipDetailToLeft ? .trailing : .leading)
        .opacity(stage1Ready ? 1.0 : 0.0)
        .onAppear {
            if !isStaticShareRender {
                interactionState.triggerDetailChoreography(for: item.id)
            }
        }
    }

    // MARK: - Header

    private var cardHeader: some View {
        HStack(alignment: .top, spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(GlassTheme.emerald.opacity(0.16))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(GlassTheme.emerald.opacity(0.44), lineWidth: 0.8)
                    )
                    .frame(width: 30, height: 30)
                Image(systemName: item.milestoneKind.symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(GlassTheme.emerald)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(item.abbr + (item.yearLabel.map { " \($0)" } ?? ""))
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(GlassTheme.textPrimary)

                    CCFRankBadge(rank: item.rank)

                    if let core = item.coreRank {
                        Text("CORE \(core)")
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(GlassTheme.textSecondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.white.opacity(0.09)))
                    }
                }

                let maskPersonal = store.isPrivacyMaskActive && item.category == .personalRevision
                Text(maskPersonal ? "🔒 在投稿件（组会隐私保护开启中）" : item.fullName)
                    .font(.system(size: 10.8, weight: .regular))
                    .foregroundStyle(GlassTheme.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 2)

            if !isStaticShareRender && store.pinnedItem?.id == item.id {
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        store.pinnedItem = nil
                        store.hoveredItem = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(GlassTheme.textMuted)
                        .frame(width: 21, height: 21)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help("关闭固定详情卡")
            }
        }
    }

    // MARK: - Hero Countdown Block

    private var heroCountdownBlock: some View {
        VStack(alignment: .leading, spacing: 3.5) {
            if let target = item.targetDate {
                let hero = DeadlineTimeEngine.formatHeroCountdown(to: target, from: store.now)
                let urgent = DeadlineTimeEngine.isUrgent(target, from: store.now)

                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    let rolledPrimary: String = {
                        if isStaticShareRender || interactionState.detailHeroDigitProgress >= 0.999 {
                            return hero.primary
                        }
                        if let targetVal = Int(hero.primary) {
                            let cur = max(0, Int(round(Double(targetVal) * interactionState.detailHeroDigitProgress)))
                            return "\(cur)"
                        }
                        return hero.primary
                    }()

                    Text(rolledPrimary)
                        .font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(countsDown: true))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(urgent ? GlassTheme.urgentCoral : Color.white)
                    Text(hero.unit)
                        .font(.system(size: 14.5, weight: .semibold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(GlassTheme.textPrimary.opacity(0.90))

                    Spacer(minLength: 4)

                    let pillText = item.workProject?.currentStatusText ?? item.milestoneKind.label
                    Text(pillText)
                        .font(.system(size: 10, weight: .bold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(urgent ? GlassTheme.urgentCoral : GlassTheme.emerald)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill((urgent ? GlassTheme.urgentCoral : GlassTheme.emerald).opacity(0.16))
                        )
                }

                if let work = item.workProject {
                    HStack(spacing: 5) {
                        Text("截止 \(DeadlineTimeEngine.formatLocalDeadline(target)) · 历时 \(work.elapsedDays(to: store.now)) 天")
                            .font(.system(size: 10.6, weight: .medium).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.86)
                            .foregroundStyle(GlassTheme.textSecondary)

                        if !isStaticShareRender {
                            Spacer(minLength: 2)
                            Button {
                                HapticEngine.subtleTick()
                                withAnimation(GlassTheme.quintOutAnimation) {
                                    store.openCalendarView(scope: .personalSubmissions, focusDate: target, pinLinkedItem: item)
                                }
                            } label: {
                                HStack(spacing: 2.5) {
                                    Image(systemName: "calendar")
                                        .font(.system(size: 8.8, weight: .bold))
                                    Text("月历")
                                        .font(.system(size: 9.2, weight: .semibold))
                                }
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(GlassTheme.emerald)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(GlassTheme.emerald.opacity(0.14)))
                            }
                            .buttonStyle(.plain)
                            .help("在学术脉搏日历中定位此截止日期")
                        }
                    }
                } else {
                    let tzLabel = DeadlineTimeEngine.localTimeZoneLabel(for: target)
                    HStack(spacing: 5) {
                        Text("\(tzLabel) \(DeadlineTimeEngine.formatLocalDeadline(target)) · 原始 \(item.rawTimezone ?? "AoE")")
                            .font(.system(size: 10.6, weight: .medium).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.86)
                            .foregroundStyle(GlassTheme.textSecondary)

                        if !isStaticShareRender {
                            Spacer(minLength: 2)
                            Button {
                                HapticEngine.subtleTick()
                                let targetScope: CalendarScopeFilter = (item.category == .personalRevision) ? .personalSubmissions : .all
                                withAnimation(GlassTheme.quintOutAnimation) {
                                    store.openCalendarView(scope: targetScope, focusDate: target, pinLinkedItem: item)
                                }
                            } label: {
                                HStack(spacing: 2.5) {
                                    Image(systemName: "calendar")
                                        .font(.system(size: 8.8, weight: .bold))
                                    Text("月历")
                                        .font(.system(size: 9.2, weight: .semibold))
                                }
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(GlassTheme.emerald)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(GlassTheme.emerald.opacity(0.14)))
                            }
                            .buttonStyle(.plain)
                            .help("在学术脉搏日历中定位此日期")
                        }
                    }

                    if let round = item.roundComment, !round.isEmpty,
                       item.category == .conferenceSubmission || item.category == .notificationAndRebuttal {
                        Text("轮次说明：\(round)")
                            .font(.system(size: 10.0, weight: .regular))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .foregroundStyle(GlassTheme.emerald.opacity(0.88))
                    }
                }

                if let place = item.place, !place.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 9.5))
                        Text("\(place)\(item.dateRangeText.map { " · \($0)" } ?? "")")
                            .font(.system(size: 10.2))
                            .lineLimit(1)
                    }
                    .foregroundStyle(GlassTheme.textMuted)
                }
            } else if let work = item.workProject {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(work.isAccepted ? "论文已正式录用" : work.currentStatusText)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(work.isAccepted ? GlassTheme.emerald : Color.white)
                    Spacer(minLength: 4)
                    Text("历时 \(work.elapsedDays(to: store.now)) 天")
                        .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(GlassTheme.emerald)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(GlassTheme.emerald.opacity(0.15)))
                }
                Text("流转轨迹：\(work.venueTrailSummary) · 已记录 \(work.events.count) 个里程碑")
                    .font(.system(size: 10.8, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(GlassTheme.textSecondary)
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text("常年滚动投稿")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(Color.white)
                    Spacer()
                    Text(item.domain.shortName)
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(GlassTheme.emerald)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(GlassTheme.emerald.opacity(0.15)))
                }
                Text(item.cycleNote ?? "全年开放常规投稿，可关注特刊或 Journal-First 通道")
                    .font(.system(size: 10.8))
                    .foregroundStyle(GlassTheme.textSecondary)
            }
        }
    }

    private var hardAbstractLockCallout: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.lock.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(GlassTheme.lockAmber)
            Text("硬前置摘要锁：须在摘要截止前完成题目与作者占坑，否则无法投递全文")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(GlassTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(7.5)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(GlassTheme.lockAmber.opacity(0.14))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(GlassTheme.lockAmber.opacity(0.45), lineWidth: 0.8)
                )
        )
    }

    private func deadlineCollisionCallout(_ alerts: [DeadlineCollisionAlert]) -> some View {
        VStack(alignment: .leading, spacing: 4.5) {
            HStack(spacing: 4.5) {
                Image(systemName: "bolt.trianglebadge.exclamationmark.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(GlassTheme.lockAmber)
                Text("截稿撞期雷达 (±5 天内多重死线预警)")
                    .font(.system(size: 9.8, weight: .bold))
                    .foregroundStyle(GlassTheme.lockAmber)
                Spacer(minLength: 0)
            }

            ForEach(alerts) { alert in
                Button {
                    HapticEngine.subtleTick()
                    withAnimation(GlassTheme.quintOutAnimation) {
                        if let target = store.focusDisplayItem(byID: alert.otherItemID) {
                            interactionState.triggerDetailChoreography(for: target.id)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        CCFRankBadge(rank: alert.otherRank)
                        Text(alert.summaryText)
                            .font(.system(size: 10, weight: .medium))
                            .lineLimit(1)
                            .foregroundStyle(GlassTheme.textPrimary)
                        Spacer(minLength: 2)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(GlassTheme.textMuted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(7.5)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(GlassTheme.lockAmber.opacity(0.11))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(GlassTheme.lockAmber.opacity(0.38), lineWidth: 0.8)
                )
        )
    }

    // MARK: - 4-Stage Conference Lifecycle Track (Clickable Stages Jump Directly to Pulse Calendar Day)

    private var lifecycleProgressTrack: some View {
        HStack(spacing: 2) {
            ForEach(Array(item.stages.enumerated()), id: \.element.id) { idx, stage in
                Button {
                    guard !isStaticShareRender, let d = stage.date else { return }
                    HapticEngine.subtleTick()
                    withAnimation(GlassTheme.quintOutAnimation) {
                        store.openCalendarView(scope: .all, focusDate: d, pinLinkedItem: item)
                    }
                } label: {
                    VStack(spacing: 3) {
                        HStack(spacing: 3) {
                            Circle()
                                .fill(
                                    stage.isCurrent
                                    ? GlassTheme.emerald
                                    : (stage.isCompleted ? GlassTheme.emerald.opacity(0.45) : Color.white.opacity(0.20))
                                )
                                .frame(width: 6.5, height: 6.5)
                                .shadow(color: stage.isCurrent ? GlassTheme.emerald : .clear, radius: 4)

                            Text(stage.label)
                                .font(.system(size: 9.5, weight: stage.isCurrent ? .bold : .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(
                                    stage.isCurrent
                                    ? GlassTheme.emerald
                                    : (stage.isCompleted ? GlassTheme.textMuted : GlassTheme.textSecondary)
                                )
                        }
                        if let d = stage.date {
                            Text(shortMonthDay(d))
                                .font(.system(size: 9.5, weight: .regular, design: .rounded).monospacedDigit())
                                .lineLimit(1)
                                .foregroundStyle(stage.isCurrent ? GlassTheme.textPrimary : GlassTheme.textMuted)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isStaticShareRender || stage.date == nil)
                .help(stage.date != nil ? "点击在学术脉搏日历中定位「\(stage.label)」日期" : "")

                if idx < item.stages.count - 1 {
                    Rectangle()
                        .fill(stage.isCompleted ? GlassTheme.emerald.opacity(0.40) : Color.white.opacity(0.12))
                        .frame(width: 8, height: 1)
                }
            }
        }
        .padding(.vertical, 6.5)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.05))
        )
    }

    // MARK: - 5-Year Submission Bar + Animated Path-Trim Emerald Acceptance Sparkline

    private var acceptanceSparklineChart: some View {
        let points = Array(item.acceptanceHistory.suffix(6))
        let activeYear = interactionState.hoveredChartYear ?? points.last?.year
        let activePoint = points.first(where: { $0.year == activeYear }) ?? points.last
        let maxSub = max(points.map(\.submitted).max() ?? 1, 1)
        let rates = points.map(\.rate)
        let minRate = max(0.0, (rates.min() ?? 0.1) - 0.05)
        let maxRate = min(1.0, (rates.max() ?? 0.4) + 0.05)

        return VStack(alignment: .leading, spacing: 7) {
            chartHeaderRow(activePoint: activePoint)

            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height - 18
                let count = max(points.count, 1)
                let slotW = w / CGFloat(count)
                let barW = min(23, slotW * 0.56)

                ZStack(alignment: .topLeading) {
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(points) { pt in
                            chartBarSlot(
                                point: pt,
                                isSelected: pt.year == activePoint?.year,
                                maxSub: maxSub,
                                barWidth: barW,
                                barAreaHeight: h,
                                slotWidth: slotW,
                                totalHeight: geo.size.height
                            )
                        }
                    }

                    sparklineCurveOverlay(
                        points: points,
                        activeYear: activePoint?.year,
                        slotW: slotW,
                        h: h,
                        minRate: minRate,
                        maxRate: maxRate
                    )
                }
            }
            .frame(height: 86)
        }
        .padding(9.5)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.black.opacity(0.22))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8)
                )
        )
    }

    private func chartHeaderRow(activePoint: AcceptanceYearPoint?) -> some View {
        HStack(spacing: 4) {
            Text("历年投稿 & 录用率")
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(GlassTheme.textSecondary)
            Spacer(minLength: 4)
            if let activePoint {
                let tooltip = "\(activePoint.year) · \(activePoint.ratePercentText) (\(activePoint.accepted)/\(activePoint.submitted))"
                Text(tooltip)
                    .font(.system(size: 9.6, weight: .bold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(Color.black.opacity(0.88))
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 2)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(0.95))
                    )
                    .opacity(Double(chartTrim))
            }
        }
    }

    private func chartBarSlot(
        point: AcceptanceYearPoint,
        isSelected: Bool,
        maxSub: Int,
        barWidth: CGFloat,
        barAreaHeight: CGFloat,
        slotWidth: CGFloat,
        totalHeight: CGFloat
    ) -> some View {
        let ratio = max(0.20, CGFloat(point.submitted) / CGFloat(maxSub))
        let animatedHeight = barAreaHeight * ratio * max(0.05, chartTrim)
        let fillGradient = isSelected
            ? LinearGradient(colors: [GlassTheme.emerald, GlassTheme.emeraldDeep], startPoint: .top, endPoint: .bottom)
            : LinearGradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0.07)], startPoint: .top, endPoint: .bottom)

        return VStack(spacing: 4) {
            Spacer(minLength: 0)
            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                .fill(fillGradient)
                .frame(width: barWidth, height: animatedHeight)
                .shadow(color: isSelected ? GlassTheme.emerald.opacity(0.32) : .clear, radius: 5)

            Text("'\(String(point.year).suffix(2))")
                .font(.system(size: 9.5, weight: isSelected ? .bold : .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(isSelected ? GlassTheme.textPrimary : GlassTheme.textMuted)
        }
        .frame(width: slotWidth, height: totalHeight)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside && !isStaticShareRender && interactionState.hoveredChartYear != point.year {
                HapticEngine.subtleTick()
                withAnimation(.easeOut(duration: 0.14)) {
                    interactionState.hoveredChartYear = point.year
                }
            }
        }
    }

    @ViewBuilder
    private func sparklineCurveOverlay(
        points: [AcceptanceYearPoint],
        activeYear: Int?,
        slotW: CGFloat,
        h: CGFloat,
        minRate: Double,
        maxRate: Double
    ) -> some View {
        if points.count >= 2 {
            let coords: [CGPoint] = points.enumerated().map { idx, pt in
                let x = slotW * (CGFloat(idx) + 0.5)
                let norm = (pt.rate - minRate) / max(0.05, maxRate - minRate)
                let y = h * (0.82 - 0.62 * CGFloat(norm))
                return CGPoint(x: x, y: y)
            }

            Path { path in
                path.move(to: coords[0])
                for i in 1..<coords.count {
                    let prev = coords[i - 1]
                    let cur = coords[i]
                    let midX = (prev.x + cur.x) * 0.5
                    path.addCurve(
                        to: cur,
                        control1: CGPoint(x: midX, y: prev.y),
                        control2: CGPoint(x: midX, y: cur.y)
                    )
                }
            }
            .trim(from: 0, to: chartTrim)
            .stroke(
                GlassTheme.emerald,
                style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
            )
            .shadow(color: GlassTheme.emerald.opacity(0.60), radius: 4, x: 0, y: 2)
            .allowsHitTesting(false)

            if chartTrim > 0.04 && chartTrim < 0.985 {
                let tupleCoords = coords.map { (x: Double($0.x), y: Double($0.y)) }
                if let bez = MotionEffectsMath.sparklineBezierPoint(points: tupleCoords, progress: Double(chartTrim)) {
                    let tipPt = CGPoint(x: bez.x, y: bez.y)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 6.5, height: 6.5)
                        .shadow(color: GlassTheme.emerald, radius: 6)
                        .position(tipPt)
                        .allowsHitTesting(false)
                }
            } else if chartTrim >= 0.985, let selIdx = points.firstIndex(where: { $0.year == activeYear }) {
                Circle()
                    .fill(Color.white)
                    .frame(width: 7.5, height: 7.5)
                    .overlay(Circle().stroke(GlassTheme.emeraldDeep, lineWidth: 2))
                    .shadow(color: GlassTheme.emerald.opacity(0.65), radius: 4)
                    .position(coords[selIdx])
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: - V2 Plan B Resubmission Relay Strip

    private func resubmissionRelayStrip(anchorLabel: String, relays: [RelayRecommendation]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(GlassTheme.emerald)
                Text("Plan B 无缝转投接力 · \(anchorLabel)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(GlassTheme.textSecondary)
                    .lineLimit(1)
            }

            CompactFlowWrapLayout(horizontalSpacing: 5.5, verticalSpacing: 5) {
                ForEach(relays) { relay in
                    Button {
                        if !isStaticShareRender {
                            HapticEngine.subtleTick()
                            store.jumpToRelayTarget(relay)
                            interactionState.triggerDetailChoreography(for: relay.targetItemID)
                        }
                    } label: {
                        HStack(spacing: 4.5) {
                            CCFRankBadge(rank: relay.rank)
                            Text(relay.abbr)
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .lineLimit(1)
                                .foregroundStyle(GlassTheme.textPrimary)
                            Text(relay.gapTagText)
                                .font(.system(size: 9.5, weight: .medium, design: .rounded).monospacedDigit())
                                .lineLimit(1)
                                .foregroundStyle(GlassTheme.emerald)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.white.opacity(0.06))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                                )
                        )
                    }
                    .buttonStyle(GlassPressButtonStyle())
                }
            }
        }
    }

    // MARK: - Journal & Revision Blocks

    private var journalDetailsBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let pub = item.publisher {
                    Label(pub, systemImage: "building.2")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(GlassTheme.textSecondary)
                }
                Spacer()
                Text(item.domain.fullName)
                    .font(.system(size: 10))
                    .foregroundStyle(GlassTheme.textMuted)
                    .lineLimit(1)
            }

            if let jf = item.journalFirstNote, !jf.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "arrow.triangle.merge")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(GlassTheme.emerald)
                    Text(jf)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(GlassTheme.textPrimary)
                }
                .padding(7.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(GlassTheme.emerald.opacity(0.11))
                )
            }

            if !item.openSpecialIssues.isEmpty && item.category == .coreJournal {
                VStack(alignment: .leading, spacing: 4) {
                    Text("当前开放特刊征稿 (Special Issues)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(GlassTheme.emerald)

                    ForEach(item.openSpecialIssues.prefix(3)) { si in
                        Button {
                            if let url = URL(string: si.url) {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            HStack {
                                Text("• \(si.title)")
                                    .font(.system(size: 10.2))
                                    .foregroundStyle(GlassTheme.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Text(String(si.deadline.prefix(10)))
                                    .font(.system(size: 9.8, design: .rounded).monospacedDigit())
                                    .foregroundStyle(GlassTheme.emerald)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(7.5)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.05)))
            }

            if !isStaticShareRender {
                Button {
                    store.openQuickAddRevision(for: item)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus.circle.fill")
                        Text("记录本刊在投 / Revision 返修截止日")
                    }
                    .font(.system(size: 10.8, weight: .semibold))
                    .foregroundStyle(GlassTheme.emerald)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Research Work Multi-Stage Submission Journey Timeline

    private func workJourneyTimelineBlock(_ work: ResearchWorkProject) -> some View {
        let maskPersonal = store.isPrivacyMaskActive
        let chronological = work.chronologicalEvents
        let displayEvents = Array(chronological.reversed())
        let needsScroll = displayEvents.count >= 4 && !isStaticShareRender

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(GlassTheme.emerald)
                Text("投稿轨迹 · \(work.venueTrailSummary)")
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(GlassTheme.textSecondary)
                Spacer(minLength: 4)
                if !isStaticShareRender {
                    Button {
                        HapticEngine.subtleTick()
                        let focus = work.nextDeadline ?? work.latestEvent?.timestamp ?? store.now
                        withAnimation(GlassTheme.quintOutAnimation) {
                            store.openCalendarView(scope: .personalSubmissions, focusDate: focus, pinLinkedItem: item)
                        }
                    } label: {
                        HStack(spacing: 2.5) {
                            Image(systemName: "calendar")
                                .font(.system(size: 8.8, weight: .bold))
                            Text("投稿日历")
                                .font(.system(size: 9.3, weight: .semibold))
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(GlassTheme.rankCCyan)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(GlassTheme.rankCCyan.opacity(0.15)))
                    }
                    .buttonStyle(GlassPressButtonStyle())
                    .help("在学术脉搏日历中查看本工作的全部投稿轨迹节点")
                }
                Text("\(displayEvents.count) 步")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(GlassTheme.emerald)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(GlassTheme.emerald.opacity(0.14)))
            }

            Group {
                if needsScroll {
                    ScrollView(.vertical, showsIndicators: false) {
                        journeyNodesStack(displayEvents: displayEvents, workID: work.id, maskPersonal: maskPersonal)
                    }
                    .frame(maxHeight: 214)
                } else {
                    journeyNodesStack(displayEvents: displayEvents, workID: work.id, maskPersonal: maskPersonal)
                }
            }
            .padding(9)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.black.opacity(0.24))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.8)
                    )
            )

            if !isStaticShareRender {
                HStack(spacing: 5) {
                    Button {
                        HapticEngine.subtleTick()
                        withAnimation(GlassTheme.quintOutAnimation) {
                            store.openQuickAddRevision(appendToWorkID: work.id)
                        }
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "plus.circle.fill")
                            Text("记新进展 / 转投")
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .font(.system(size: 10.6, weight: .bold))
                        .foregroundStyle(Color(red: 0.04, green: 0.14, blue: 0.06))
                        .padding(.horizontal, 9.5)
                        .padding(.vertical, 5.5)
                        .background(Capsule().fill(GlassTheme.emerald))
                    }
                    .buttonStyle(GlassPressButtonStyle())

                    Button {
                        HapticEngine.subtleTick()
                        withAnimation(GlassTheme.quintOutAnimation) {
                            store.openEditWorkMetadata(workID: work.id)
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "pencil")
                                .font(.system(size: 9.2, weight: .bold))
                            Text("编辑")
                        }
                        .font(.system(size: 10.3, weight: .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(GlassTheme.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5.5)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(GlassPressButtonStyle())
                    .help("修改科研工作标题、目标刊物或待办截止日期")

                    Button {
                        HapticEngine.alignmentClick()
                        let wasArchived = work.isArchived
                        store.toggleWorkArchived(work.id)
                        store.showToast(wasArchived ? "已恢复《\(work.title)》至在研列表" : "已归档《\(work.title)》")
                    } label: {
                        Text(work.isArchived ? "恢复" : "归档")
                            .font(.system(size: 10.3, weight: .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(work.isArchived ? GlassTheme.emerald : GlassTheme.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5.5)
                            .background(Capsule().fill(work.isArchived ? GlassTheme.emerald.opacity(0.14) : Color.white.opacity(0.07)))
                    }
                    .buttonStyle(GlassPressButtonStyle())

                    Spacer(minLength: 2)

                    Button {
                        HapticEngine.alignmentClick()
                        store.deleteResearchWork(work.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10.5))
                            .foregroundStyle(GlassTheme.urgentCoral)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(GlassTheme.urgentCoral.opacity(0.13)))
                    }
                    .buttonStyle(GlassPressButtonStyle())
                    .help("删除该工作档案（支持 6 秒内一键撤销或按 ⌘Z 恢复）")
                }
            }
        }
    }

    private func journeyNodesStack(
        displayEvents: [SubmissionJourneyEvent],
        workID: String,
        maskPersonal: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(displayEvents.enumerated()), id: \.element.id) { idx, ev in
                journeyEventNodeRow(
                    event: ev,
                    workID: workID,
                    isTopRow: idx == 0,
                    isBottomRow: idx == displayEvents.count - 1,
                    isLatestMilestone: idx == 0 && displayEvents.count > 1,
                    canDelete: displayEvents.count > 1 && !isStaticShareRender,
                    maskPersonal: maskPersonal
                )
            }
        }
    }

    private func journeyEventNodeRow(
        event: SubmissionJourneyEvent,
        workID: String,
        isTopRow: Bool,
        isBottomRow: Bool,
        isLatestMilestone: Bool,
        canDelete: Bool,
        maskPersonal: Bool
    ) -> some View {
        let nodeColor = eventAccentColor(event.kind)

        return HStack(alignment: .top, spacing: 8) {
            // Left Vertical Optical Connector & Node Dot
            VStack(spacing: 0) {
                Rectangle()
                    .fill(isTopRow ? Color.clear : Color.white.opacity(0.16))
                    .frame(width: 1.2, height: 5)

                ZStack {
                    if event.kind == .accepted {
                        Circle()
                            .stroke(GlassTheme.rankAGold.opacity(0.55), lineWidth: 1.1)
                            .frame(width: 20, height: 20)
                            .shadow(color: GlassTheme.rankAGold.opacity(0.5), radius: 4)
                    }
                    Circle()
                        .fill(nodeColor.opacity(isTopRow ? 0.28 : 0.14))
                        .frame(width: 16, height: 16)
                    Image(systemName: event.kind.symbolName)
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(nodeColor)
                }

                if !isBottomRow {
                    Rectangle()
                        .fill(Color.white.opacity(0.16))
                        .frame(width: 1.2)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: 16)

            // Right Event Details
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 4) {
                    CCFRankBadge(rank: event.rank)
                    Text(event.venueAbbr)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(GlassTheme.textPrimary)

                    Text(event.kind.label)
                        .font(.system(size: 10.1, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(nodeColor)

                    if isLatestMilestone {
                        Text("当前")
                            .font(.system(size: 8.3, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(GlassTheme.emerald)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 0.8)
                            .background(Capsule().fill(GlassTheme.emerald.opacity(0.16)))
                    }

                    Spacer(minLength: 2)

                    Button {
                        guard !isStaticShareRender else { return }
                        HapticEngine.subtleTick()
                        withAnimation(GlassTheme.quintOutAnimation) {
                            store.openCalendarView(scope: .personalSubmissions, focusDate: event.timestamp, pinLinkedItem: item)
                        }
                    } label: {
                        Text(shortYearMonthDay(event.timestamp))
                            .font(.system(size: 9.5, weight: .regular, design: .rounded).monospacedDigit())
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(GlassTheme.textMuted)
                    }
                    .buttonStyle(.plain)
                    .disabled(isStaticShareRender)
                    .help("点击在日历中定位此投稿节点日期")

                    if canDelete {
                        Button {
                            HapticEngine.subtleTick()
                            store.deleteJourneyEvent(workID: workID, eventID: event.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(GlassTheme.textMuted)
                        }
                        .buttonStyle(.plain)
                        .help("移除此条记录（可按 ⌘Z 撤销）")
                    }
                }

                if !maskPersonal {
                    if event.manuscriptID != nil || event.reviewScores != nil {
                        HStack(spacing: 5) {
                            if let mid = event.manuscriptID, !mid.isEmpty {
                                Text("稿号 \(mid)")
                                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(GlassTheme.textSecondary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.06)))
                            }
                            if let sc = event.reviewScores, !sc.isEmpty {
                                Text("审稿 \(sc)")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .foregroundStyle(GlassTheme.lockAmber)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(RoundedRectangle(cornerRadius: 4).fill(GlassTheme.lockAmber.opacity(0.12)))
                            }
                        }
                    }

                    if !event.note.isEmpty {
                        Text(event.note)
                            .font(.system(size: 10))
                            .foregroundStyle(GlassTheme.textSecondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.bottom, isBottomRow ? 2 : 8)
        }
    }

    private func eventAccentColor(_ kind: SubmissionEventKind) -> Color {
        switch kind {
        case .accepted, .cameraReady:
            return GlassTheme.emerald
        case .majorRevision, .minorRevision:
            return GlassTheme.lockAmber
        case .rejected, .withdrawn:
            return GlassTheme.rankCCyan
        case .submitted, .rebuttalSubmitted, .revisionSubmitted:
            return Color.white.opacity(0.92)
        case .drafting, .abstractRegistered:
            return GlassTheme.textSecondary
        }
    }

    private func shortYearMonthDay(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yy/MM/dd"
        return f.string(from: date)
    }

    private func revisionDetailsBlock(_ rev: CustomRevisionTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !rev.notes.isEmpty && !store.isPrivacyMaskActive {
                Text(rev.notes)
                    .font(.system(size: 10.8))
                    .foregroundStyle(GlassTheme.textSecondary)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.05)))
            }
            if !isStaticShareRender {
                HStack(spacing: 8) {
                    Button {
                        HapticEngine.alignmentClick()
                        store.toggleRevisionCompleted(rev.id)
                        store.showToast("✓ 已标记返修完成：\(rev.venueAbbr)")
                    } label: {
                        Label("标记已提交", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 10.8, weight: .semibold))
                            .foregroundStyle(Color(red: 0.04, green: 0.14, blue: 0.06))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(GlassTheme.emerald))
                    }
                    .buttonStyle(.plain)

                    Button {
                        store.deleteRevisionTask(rev.id)
                    } label: {
                        Label("删除", systemImage: "trash")
                            .font(.system(size: 10.8))
                            .foregroundStyle(GlassTheme.urgentCoral)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(GlassTheme.urgentCoral.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Action Footer (with Sprint Toggle & 1-Click Clipboard Glass Share Card)

    private var actionFooter: some View {
        let isSprinting = store.isSprinting(item)

        return HStack(spacing: 4) {
            if item.category != .personalRevision {
                let watched = store.isWatched(item)
                actionButton(
                    title: watched ? "已关注" : "关注",
                    symbol: watched ? "star.fill" : "star",
                    highlighted: watched,
                    tint: GlassTheme.emerald
                ) {
                    HapticEngine.subtleTick()
                    store.toggleWatch(item)
                }
            }

            if item.targetDate != nil {
                actionButton(
                    title: isSprinting ? "冲刺中" : "冲刺",
                    symbol: "flame.fill",
                    highlighted: isSprinting,
                    tint: GlassTheme.lockAmber
                ) {
                    HapticEngine.alignmentClick()
                    store.toggleActiveSprint(for: item)
                }

                actionButton(
                    title: "日历",
                    symbol: "calendar.badge.plus",
                    highlighted: false,
                    tint: GlassTheme.emerald
                ) {
                    Task {
                        do {
                            let msg = try await CalendarExportService.syncToAppleCalendar(item: item)
                            store.showToast(msg)
                        } catch {
                            exportSingleICS()
                        }
                    }
                }
            }

            // 1-Click Copy Studio Glass Share Card PNG to Clipboard
            actionButton(
                title: "分享",
                symbol: "camera.viewfinder",
                highlighted: false,
                tint: GlassTheme.emerald
            ) {
                ShareCardRenderer.copyShareCardToClipboard(
                    item: item,
                    store: store,
                    interactionState: interactionState
                )
            }

            Spacer(minLength: 2)

            actionButton(
                title: "官网",
                symbol: "arrow.up.right",
                highlighted: true,
                tint: GlassTheme.emerald
            ) {
                if let url = URL(string: item.cfpLink ?? item.link) {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    private var shareWatermarkFooter: some View {
        HStack {
            HStack(spacing: 5) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(GlassTheme.emerald)
                Text("PaperPulse · macOS 学术截稿与投稿脉搏")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(GlassTheme.textSecondary)
            }
            Spacer()
            Text(item.domain.shortName)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(GlassTheme.textMuted)
        }
    }

    private func actionButton(
        title: String,
        symbol: String,
        highlighted: Bool,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 9.8, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.2, weight: .semibold))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(highlighted ? tint : GlassTheme.textPrimary)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(highlighted ? tint.opacity(0.16) : Color.white.opacity(0.07))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                highlighted ? tint.opacity(0.45) : Color.white.opacity(0.14),
                                lineWidth: 0.8
                            )
                    )
            )
        }
        .buttonStyle(GlassPressButtonStyle())
    }

    private func exportSingleICS() {
        let ics = CalendarExportService.generateICS(for: [item])
        let savePanel = NSSavePanel()
        savePanel.nameFieldStringValue = "\(item.abbr)-\(item.milestoneKind.rawValue).ics"
        savePanel.allowedContentTypes = [UTType(filenameExtension: "ics") ?? .plainText]
        NSApp.activate(ignoringOtherApps: true)
        if savePanel.runModal() == .OK, let url = savePanel.url {
            try? ics.data(using: .utf8)?.write(to: url, options: .atomic)
            store.showToast("已保存 \(url.lastPathComponent)")
        }
    }

    private func shortMonthDay(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM/dd"
        return f.string(from: date)
    }
}

// MARK: - 1-Click Studio Glass Share Card Clipboard Exporter

@MainActor
public enum ShareCardRenderer {
    public static func copyShareCardToClipboard(
        item: TrackedDisplayItem,
        store: CCFDataStore,
        interactionState: PanelInteractionState
    ) {
        let shareScene = ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.14, green: 0.095, blue: 0.06),
                    Color(red: 0.06, green: 0.06, blue: 0.075)
                ],
                startPoint: .topTrailing,
                endPoint: .bottomLeading
            )
            RadialGradient(
                colors: [
                    Color(red: 0.94, green: 0.64, blue: 0.32).opacity(0.32),
                    GlassTheme.emerald.opacity(0.12),
                    Color.clear
                ],
                center: UnitPoint(x: 0.76, y: 0.20),
                startRadius: 10,
                endRadius: 280
            )

            FloatingDetailCardView(
                item: item,
                store: store,
                interactionState: interactionState,
                isStaticShareRender: true
            )
            .padding(22)
        }
        .fixedSize()
        .environment(\.colorScheme, .dark)
        .environment(\.useInWindowGlassPreview, true)

        let host = NSHostingView(rootView: shareScene)
        let fitting = host.fittingSize
        let size = NSSize(width: max(356, fitting.width), height: max(260, fitting.height))
        host.frame = NSRect(origin: .zero, size: size)

        let offscreen = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -5000, y: -5000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        offscreen.appearance = NSAppearance(named: .darkAqua)
        offscreen.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.04))

        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setData(png, forType: .png)
                HapticEngine.alignmentClick()
                store.showToast("高清分享图已复制，可直接 ⌘V 发至微信/飞书")
            }
        }
        offscreen.orderOut(nil)
    }
}
