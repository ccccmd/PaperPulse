import SwiftUI
import PaperPulseCore

public struct AcademicCalendarPulseView: View {
    @ObservedObject public var store: CCFDataStore
    @ObservedObject public var interactionState: PanelInteractionState
    @Namespace private var calendarNamespace

    public init(store: CCFDataStore, interactionState: PanelInteractionState) {
        self.store = store
        self.interactionState = interactionState
    }

    public var body: some View {
        let snap = store.currentCalendarSnapshot()
        let todayKey = CalendarDayKey(date: store.now)
        let isViewingTodayMonth = (snap.year == todayKey.year && snap.month == todayKey.month)

        VStack(alignment: .leading, spacing: 7) {
            scopeAndModeBar

            monthNavigationBar(snap: snap, todayKey: todayKey, isViewingTodayMonth: isViewingTodayMonth)

            if snap.usingPreviewFallback {
                previewFallbackBanner
            }

            weekdayHeaderRow

            monthGrid(snap: snap)
                .id("cal-grid-\(snap.year)-\(snap.month)")
                .transition(
                    .asymmetric(
                        insertion: .opacity.combined(with: .offset(x: store.calendarSlideDirection >= 0 ? 12 : -12)),
                        removal: .opacity.combined(with: .offset(x: store.calendarSlideDirection >= 0 ? -12 : 12))
                    )
                )

            legendAndQuickLogBar(snap: snap)

            Divider()
                .overlay(Color.white.opacity(0.09))

            agendaScrollSection(snap: snap)
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Top Scope Switcher (全部脉搏 | 关注会议 | 我的投稿) + Return to List

    private var scopeAndModeBar: some View {
        HStack(spacing: 4) {
            HStack(spacing: 2) {
                ForEach(CalendarScopeFilter.allCases) { scope in
                    let active = store.calendarScope == scope
                    Button {
                        HapticEngine.subtleTick()
                        withAnimation(GlassTheme.quintOutAnimation) {
                            store.setCalendarScope(scope)
                        }
                    } label: {
                        HStack(spacing: 3) {
                            if scope == .watchedVenues {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 8.5, weight: .bold))
                            } else if scope == .personalSubmissions {
                                Image(systemName: "square.and.pencil")
                                    .font(.system(size: 8.5, weight: .bold))
                            }
                            Text(scope.title)
                                .font(.system(size: 10.2, weight: active ? .bold : .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(active ? Color(red: 0.04, green: 0.14, blue: 0.06) : GlassTheme.textSecondary)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 4.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(active ? GlassTheme.emerald : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.06))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
                    )
            )

            Spacer(minLength: 2)

            Button {
                HapticEngine.subtleTick()
                withAnimation(GlassTheme.quintOutAnimation) {
                    store.closeCalendarView()
                }
            } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text("列表")
                        .font(.system(size: 10.2, weight: .semibold))
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(GlassTheme.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.07))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                        )
                )
            }
            .buttonStyle(.plain)
            .help("返回手风琴分类列表视图 (Esc)")
        }
    }

    // MARK: - Month Stepper & Monthly Pulse Summary

    private func monthNavigationBar(
        snap: CalendarViewSnapshot,
        todayKey: CalendarDayKey,
        isViewingTodayMonth: Bool
    ) -> some View {
        HStack(spacing: 6) {
            Button {
                HapticEngine.subtleTick()
                withAnimation(GlassTheme.quintOutAnimation) {
                    store.stepCalendarMonth(-1)
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(GlassTheme.textPrimary)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.white.opacity(0.07))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.13), lineWidth: 0.8)
                            )
                    )
            }
            .buttonStyle(.plain)
            .help("上一个月")

            Text(snap.monthTitle)
                .font(.system(size: 13.5, weight: .bold, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(GlassTheme.textPrimary)

            monthSummaryBadges(snap: snap)

            Spacer(minLength: 2)

            if !isViewingTodayMonth || snap.selectedDay != todayKey {
                Button {
                    HapticEngine.subtleTick()
                    withAnimation(GlassTheme.quintOutAnimation) {
                        store.jumpCalendarToToday()
                    }
                } label: {
                    Text("今")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(GlassTheme.emerald)
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(GlassTheme.emerald.opacity(0.14))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(GlassTheme.emerald.opacity(0.42), lineWidth: 0.8)
                                )
                        )
                }
                .buttonStyle(.plain)
                .help("回到今天")
            }

            Button {
                HapticEngine.subtleTick()
                withAnimation(GlassTheme.quintOutAnimation) {
                    store.stepCalendarMonth(1)
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(GlassTheme.textPrimary)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.white.opacity(0.07))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.13), lineWidth: 0.8)
                            )
                    )
            }
            .buttonStyle(.plain)
            .help("下一个月")
        }
    }

    @ViewBuilder
    private func monthSummaryBadges(snap: CalendarViewSnapshot) -> some View {
        HStack(spacing: 4) {
            if snap.watchedMonthCount > 0 {
                Text("关注 \(snap.watchedMonthCount)")
                    .font(.system(size: 9.2, weight: .semibold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(GlassTheme.rankAGold)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(GlassTheme.rankAGold.opacity(0.14)))
            }
            if snap.personalMonthCount > 0 {
                Text("投稿 \(snap.personalMonthCount)")
                    .font(.system(size: 9.2, weight: .semibold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(GlassTheme.rankCCyan)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(GlassTheme.rankCCyan.opacity(0.15)))
            }
        }
    }

    private var previewFallbackBanner: some View {
        HStack(spacing: 5) {
            Image(systemName: "sparkles")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(GlassTheme.rankAGold)
            Text("尚未点亮 ★ 关注会议，当前预览近期临期学术节点")
                .font(.system(size: 9.8, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(GlassTheme.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(GlassTheme.rankAGold.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(GlassTheme.rankAGold.opacity(0.28), lineWidth: 0.75)
                )
        )
    }

    // MARK: - 7-Column Weekday Header & 6x7 Interactive Frosted-Glass Month Grid

    private var weekdayHeaderRow: some View {
        HStack(spacing: 3) {
            ForEach(Array(AcademicCalendarEngine.weekdayHeaders.enumerated()), id: \.offset) { idx, label in
                Text(label)
                    .font(.system(size: 9.8, weight: .semibold, design: .rounded))
                    .foregroundStyle(idx >= 5 ? GlassTheme.textMuted : GlassTheme.textSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 1)
    }

    private func monthGrid(snap: CalendarViewSnapshot) -> some View {
        let cells = snap.cells
        let rowCount = max(cells.count / 7, 0)
        let selectedCell = cells.first(where: { $0.dayKey == snap.selectedDay })

        return VStack(spacing: 3) {
            ForEach(0..<rowCount, id: \.self) { row in
                HStack(spacing: 3) {
                    ForEach(0..<7, id: \.self) { col in
                        let cell = cells[row * 7 + col]
                        dayCellView(cell: cell, isSelected: cell.dayKey == snap.selectedDay)
                    }
                }
            }
        }
        .background(
            ZStack {
                if let sel = selectedCell {
                    let lensFill = sel.hasAcceptedCelebration
                        ? GlassTheme.rankAGold.opacity(0.24)
                        : GlassTheme.emerald.opacity(0.20)
                    let lensBorder = sel.hasAcceptedCelebration
                        ? GlassTheme.rankAGold.opacity(0.82)
                        : GlassTheme.emerald.opacity(0.78)
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(lensFill)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(lensBorder, lineWidth: 1.05)
                        )
                        .matchedGeometryEffect(
                            id: "cal-anchor-\(sel.id)",
                            in: calendarNamespace,
                            properties: .frame,
                            isSource: false
                        )
                        .allowsHitTesting(false)
                }
            }
        )
    }

    private func dayCellView(cell: CalendarGridCell, isSelected: Bool) -> some View {
        let hoverKey = "cal-cell-\(cell.id)"
        let isHovered = interactionState.hoveredRowID == hoverKey
        let hasEntries = !cell.entries.isEmpty

        let fillStyle: Color = {
            if isSelected {
                return cell.hasAcceptedCelebration
                    ? GlassTheme.rankAGold.opacity(0.24)
                    : GlassTheme.emerald.opacity(0.20)
            }
            if cell.hasAcceptedCelebration {
                return GlassTheme.rankAGold.opacity(cell.isCurrentMonth ? 0.14 : 0.07)
            }
            if isHovered {
                return Color.white.opacity(0.11)
            }
            if cell.isToday {
                return GlassTheme.emerald.opacity(0.08)
            }
            if hasEntries && cell.isCurrentMonth {
                return Color.white.opacity(0.05)
            }
            return Color.white.opacity(cell.isCurrentMonth ? 0.018 : 0.006)
        }()

        let borderColor: Color = {
            if isSelected {
                return cell.hasAcceptedCelebration ? GlassTheme.rankAGold.opacity(0.82) : GlassTheme.emerald.opacity(0.78)
            }
            if cell.hasAcceptedCelebration {
                return GlassTheme.rankAGold.opacity(0.50)
            }
            if cell.isToday {
                return GlassTheme.emerald.opacity(0.52)
            }
            if cell.hasUrgentDeadline && cell.isCurrentMonth {
                return GlassTheme.urgentCoral.opacity(0.40)
            }
            if isHovered {
                return Color.white.opacity(0.25)
            }
            return Color.white.opacity(hasEntries && cell.isCurrentMonth ? 0.11 : 0.04)
        }()

        let textColor: Color = {
            if !cell.isCurrentMonth {
                return GlassTheme.textMuted.opacity(0.46)
            }
            if isSelected {
                return Color.white
            }
            if cell.hasAcceptedCelebration {
                return GlassTheme.rankAGold
            }
            if cell.isToday {
                return GlassTheme.emerald
            }
            if hasEntries {
                return GlassTheme.textPrimary
            }
            return cell.isWeekend ? GlassTheme.textMuted : GlassTheme.textSecondary
        }()

        return Button {
            HapticEngine.subtleTick()
            let previousID = store.pinnedItem?.id
            let wasCardVisible = (store.inspectedItem != nil)
            withAnimation(.easeOut(duration: 0.18)) {
                store.selectCalendarDay(cell.dayKey, autoPinFirstEntry: true)
                if let newID = store.pinnedItem?.id, newID != previousID {
                    interactionState.triggerDetailChoreography(
                        for: newID,
                        wasCardAlreadyVisible: wasCardVisible
                    )
                }
            }
        } label: {
            VStack(spacing: 2.5) {
                Text("\(cell.dayKey.day)")
                    .font(.system(
                        size: 11.2,
                        weight: (isSelected || cell.isToday || hasEntries) ? .bold : .medium,
                        design: .rounded
                    ).monospacedDigit())
                    .lineLimit(1)
                    .foregroundStyle(textColor)

                // Dual-Shape Event Markers: Circles = Watched Venues, Capsules/Star = Personal Submissions
                HStack(spacing: 2) {
                    let previewEntries = Array(cell.entries.prefix(3))
                    ForEach(previewEntries) { entry in
                        markerGlyph(for: entry)
                    }
                    if cell.entries.count > 3 {
                        Text("+")
                            .font(.system(size: 7.5, weight: .bold, design: .rounded))
                            .foregroundStyle(GlassTheme.textSecondary)
                    }
                }
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 33)
            .background(
                ZStack {
                    Color.clear
                        .matchedGeometryEffect(id: "cal-anchor-\(cell.id)", in: calendarNamespace, isSource: true)

                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isSelected ? Color.clear : fillStyle)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(isSelected ? Color.clear : borderColor, lineWidth: cell.isToday ? 1.0 : 0.75)
                        )
                }
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            interactionState.handleRowHoverChanged(
                inside: inside,
                rowKey: hoverKey,
                item: nil,
                horizonDays: nil,
                in: store
            )
        }
    }

    @ViewBuilder
    private func markerGlyph(for entry: CalendarEventEntry) -> some View {
        let color = entryAccentColor(entry)
        switch entry.kind {
        case .personalAcceptedMilestone:
            ZStack {
                Circle()
                    .fill(GlassTheme.emerald.opacity(0.38))
                    .frame(width: 7, height: 7)
                Circle()
                    .fill(GlassTheme.rankAGold)
                    .frame(width: 4.5, height: 4.5)
            }
        case .personalHistoryMilestone, .personalUpcomingDeadline:
            Capsule(style: .continuous)
                .fill(color)
                .frame(width: 7.5, height: 4.3)
        case .watchedAbstract, .watchedPaper, .watchedRebuttal, .watchedDecision, .watchedSpecialIssue:
            Circle()
                .fill(color)
                .frame(width: 4.6, height: 4.6)
        }
    }

    // MARK: - Dual-Shape Legend & 1-Click Pre-Filled Date Milestone Trigger

    private func legendAndQuickLogBar(snap: CalendarViewSnapshot) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 3) {
                Circle()
                    .fill(GlassTheme.rankAGold)
                    .frame(width: 4.8, height: 4.8)
                Text("关注会议")
                    .font(.system(size: 9.3, weight: .medium))
                    .foregroundStyle(GlassTheme.textMuted)
            }

            HStack(spacing: 3) {
                Capsule(style: .continuous)
                    .fill(GlassTheme.rankCCyan)
                    .frame(width: 7.5, height: 4.3)
                Text("我的投稿")
                    .font(.system(size: 9.3, weight: .medium))
                    .foregroundStyle(GlassTheme.textMuted)
            }

            HStack(spacing: 2.5) {
                Circle()
                    .fill(GlassTheme.rankAGold)
                    .frame(width: 4.8, height: 4.8)
                    .overlay(Circle().stroke(GlassTheme.emerald, lineWidth: 1))
                Text("录用")
                    .font(.system(size: 9.3, weight: .medium))
                    .foregroundStyle(GlassTheme.textMuted)
            }

            Spacer(minLength: 2)

            Button {
                HapticEngine.subtleTick()
                let prefillDate = snap.selectedDay.toDate()
                store.openQuickAddRevision(overrideEventDate: prefillDate)
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 9.8, weight: .bold))
                    Text("在 \(snap.selectedDay.shortDateLabel) 记投稿")
                        .font(.system(size: 9.8, weight: .semibold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(GlassTheme.emerald)
                .padding(.horizontal, 7.5)
                .padding(.vertical, 3.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(GlassTheme.emerald.opacity(0.13))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(GlassTheme.emerald.opacity(0.38), lineWidth: 0.8)
                        )
                )
            }
            .buttonStyle(.plain)
            .help("以 \(snap.selectedDay.shortDateLabel) 作为默认日期，快速新建科研工作或记录投稿节点")
        }
    }

    // MARK: - Selected Day & Monthly Academic Pulse Agenda Stream

    private func agendaScrollSection(snap: CalendarViewSnapshot) -> some View {
        let otherMonthEntries = snap.monthEntries.filter { $0.dayKey != snap.selectedDay }

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 6) {
                // Group 1: Selected Day
                HStack(spacing: 5) {
                    Text("\(snap.selectedDay.shortDateLabel) · 当日脉搏")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(GlassTheme.textPrimary)
                    if !snap.selectedDayEntries.isEmpty {
                        Text("\(snap.selectedDayEntries.count)")
                            .font(.system(size: 9.2, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(GlassTheme.emerald)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(GlassTheme.emerald.opacity(0.15)))
                    }
                    Spacer()
                }

                if snap.selectedDayEntries.isEmpty {
                    Text("当日暂无已关注会议或个人投稿节点")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(GlassTheme.textMuted)
                        .padding(.vertical, 3)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(snap.selectedDayEntries) { entry in
                            agendaEntryRow(entry: entry, showDatePrefix: false)
                        }
                    }
                }

                // Group 2: Other entries in the same month (so the calendar stream is always richly glanceable)
                if !otherMonthEntries.isEmpty {
                    HStack(spacing: 5) {
                        Text("本月其他节点 (\(otherMonthEntries.count))")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(GlassTheme.textSecondary)
                        Spacer()
                    }
                    .padding(.top, 4)

                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(otherMonthEntries) { entry in
                            agendaEntryRow(entry: entry, showDatePrefix: true)
                        }
                    }
                } else if snap.monthEntries.isEmpty {
                    emptyMonthCard(hasAnyEntriesInScope: !snap.allEntries.isEmpty)
                }
            }
            .padding(.bottom, 4)
        }
    }

    private func agendaEntryRow(entry: CalendarEventEntry, showDatePrefix: Bool) -> some View {
        let rowKey = "cal-entry-\(entry.id)"
        let isHovered = interactionState.hoveredRowID == rowKey
        let isPinned = (entry.linkedDisplayItemID != nil && store.pinnedItem?.id == entry.linkedDisplayItemID)
        let accent = entryAccentColor(entry)
        let maskPersonal = store.isPrivacyMaskActive && entry.kind.isPersonal

        return Button {
            HapticEngine.subtleTick()
            let wasCardVisible = (store.inspectedItem != nil)
            withAnimation(.easeOut(duration: 0.18)) {
                store.selectCalendarEntry(entry)
                if let linkedID = entry.linkedDisplayItemID {
                    interactionState.triggerDetailChoreography(
                        for: linkedID,
                        wasCardAlreadyVisible: wasCardVisible
                    )
                }
            }
        } label: {
            HStack(spacing: 6.5) {
                if showDatePrefix {
                    Text(String(format: "%02d/%02d", entry.dayKey.month, entry.dayKey.day))
                        .font(.system(size: 9.8, weight: .bold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(GlassTheme.textMuted)
                        .frame(width: 34, alignment: .leading)
                } else {
                    markerGlyph(for: entry)
                        .frame(width: 10)
                }

                CCFRankBadge(rank: entry.rank)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(entry.venueAbbr)
                            .font(.system(size: 11.2, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .foregroundStyle(GlassTheme.textPrimary)

                        Text(entry.badgeLabel)
                            .font(.system(size: 9.2, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(accent)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(accent.opacity(0.15)))
                    }

                    Text(maskPersonal ? "🔒 个人投稿记录（组会隐私保护中）" : entry.title)
                        .font(.system(size: 9.8, weight: .regular))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(GlassTheme.textSecondary)
                }

                Spacer(minLength: 2)

                Text(relativeDayTag(for: entry))
                    .font(.system(size: 9.8, weight: .semibold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(entry.isUrgent && !entry.isPast ? GlassTheme.urgentCoral : (entry.isPast ? GlassTheme.textMuted : GlassTheme.textSecondary))
            }
            .padding(.horizontal, 7.5)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        isPinned
                        ? GlassTheme.emerald.opacity(0.14)
                        : (isHovered ? Color.white.opacity(0.10) : Color.white.opacity(0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(
                                isPinned
                                ? GlassTheme.emerald.opacity(0.45)
                                : (isHovered ? Color.white.opacity(0.22) : Color.white.opacity(0.08)),
                                lineWidth: 0.8
                            )
                    )
            )
            .padding(.vertical, 2.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            let resolved = store.resolveDisplayItem(byID: entry.linkedDisplayItemID)
            interactionState.handleRowHoverChanged(
                inside: inside,
                rowKey: rowKey,
                item: resolved,
                horizonDays: nil,
                in: store
            )
        }
    }

    private func emptyMonthCard(hasAnyEntriesInScope: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(store.calendarScope == .personalSubmissions
                 ? "本月暂无个人投稿里程碑或待办截止日"
                 : "本月暂无已关注会议或个人投稿节点")
                .font(.system(size: 10.2, weight: .medium))
                .foregroundStyle(GlassTheme.textMuted)

            if hasAnyEntriesInScope {
                Button {
                    HapticEngine.subtleTick()
                    withAnimation(GlassTheme.quintOutAnimation) {
                        store.jumpCalendarToNearestEntry()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "scope")
                            .font(.system(size: 9.5, weight: .bold))
                        Text("跳至最近的学术节点月份")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(GlassTheme.emerald)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(GlassTheme.emerald.opacity(0.14)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.white.opacity(0.03))
        )
    }

    private func entryAccentColor(_ entry: CalendarEventEntry) -> Color {
        if entry.isUrgent && !entry.isPast {
            return GlassTheme.urgentCoral
        }
        switch entry.kind {
        case .personalAcceptedMilestone:
            return GlassTheme.emerald
        case .personalUpcomingDeadline:
            return GlassTheme.lockAmber
        case .personalHistoryMilestone:
            return GlassTheme.rankCCyan
        case .watchedDecision, .watchedRebuttal:
            return GlassTheme.emerald
        case .watchedAbstract, .watchedPaper, .watchedSpecialIssue:
            return GlassTheme.rankAGold
        }
    }

    private func relativeDayTag(for entry: CalendarEventEntry) -> String {
        let diffSec = entry.timestamp.timeIntervalSince(store.now)
        if abs(diffSec) < 3600 && entry.dayKey == CalendarDayKey(date: store.now) {
            return "今天"
        }
        if diffSec > 0 {
            return DeadlineTimeEngine.formatCompactCountdown(to: entry.timestamp, from: store.now)
        } else {
            let daysAgo = Int(abs(diffSec) / 86400)
            return daysAgo == 0 ? "今日已过" : "\(daysAgo)天前"
        }
    }
}
