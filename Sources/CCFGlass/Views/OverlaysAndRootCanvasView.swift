import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CCFGlassCore

// MARK: - Root Transparent Desktop Canvas

public struct RootDesktopGlassCanvasView: View {
    @ObservedObject public var store: CCFDataStore
    @ObservedObject public var interactionState: PanelInteractionState

    public init(store: CCFDataStore, interactionState: PanelInteractionState) {
        self.store = store
        self.interactionState = interactionState
    }

    public var body: some View {
        ZStack(alignment: interactionState.flipDetailToLeft ? .topTrailing : .topLeading) {
            Color.clear

            if interactionState.isEdgeTucked {
                EdgePeekHandleView(store: store, interactionState: interactionState)
                    .padding(.top, 160)
                    .transition(.opacity)
            } else if !store.isExpanded {
                CollapsedRailView(store: store, interactionState: interactionState)
                    .padding(.top, 14)
                    .padding(.horizontal, 12)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: interactionState.flipDetailToLeft ? .topTrailing : .topLeading)))
            } else {
                HStack(alignment: .top, spacing: 12) {
                    if interactionState.flipDetailToLeft {
                        floatingDetailSlot
                        ExpandedSidebarView(store: store, interactionState: interactionState)
                    } else {
                        ExpandedSidebarView(store: store, interactionState: interactionState)
                        floatingDetailSlot
                    }
                }
                .padding(.top, 14)
                .padding(.horizontal, 12)
                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: interactionState.flipDetailToLeft ? .topTrailing : .topLeading)))
            }
        }
        .frame(
            width: FloatingGlassPanel.canvasSize.width,
            height: FloatingGlassPanel.canvasSize.height,
            alignment: interactionState.flipDetailToLeft ? .topTrailing : .topLeading
        )
        .coordinateSpace(name: "WindowCanvas")
        .onPreferenceChange(InteractiveGlassRectsKey.self) { rects in
            interactionState.interactiveRects = rects
        }
    }

    @ViewBuilder
    private var floatingDetailSlot: some View {
        if let activeItem = store.inspectedItem,
           !store.isShowingAddRevision,
           !store.isShowingSettings {
            FloatingDetailCardView(
                item: activeItem,
                store: store,
                interactionState: interactionState
            )
            .padding(.top, 54)
            .onHover { inside in
                interactionState.isCursorInsideDetailCard = inside
                if !inside && store.pinnedItem == nil {
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 140_000_000)
                        if !interactionState.isCursorInsideDetailCard && store.pinnedItem == nil {
                            withAnimation(.easeOut(duration: 0.18)) {
                                store.hoveredItem = nil
                            }
                        }
                    }
                }
            }
            .transition(
                .opacity.combined(
                    with: .scale(
                        scale: 0.95,
                        anchor: interactionState.flipDetailToLeft ? .trailing : .leading
                    )
                )
            )
        }
    }
}

// MARK: - Add Personal Revision / Submission Milestone Glass Overlay

public struct AddRevisionOverlayView: View {
    @ObservedObject public var store: CCFDataStore
    @ObservedObject public var interactionState: PanelInteractionState

    private let venuePresets = [
        "TOSEM", "TSE", "ESE (EMSE)", "JSS", "IST", "ASE", "ICSE", "FSE", "TPAMI", "TDSC"
    ]
    private let stagePresets = [
        "Major Revision (R1)",
        "Minor Revision (R2)",
        "Camera Ready 终稿",
        "Journal 特刊投稿",
        "Artifact Evaluation"
    ]

    public init(store: CCFDataStore, interactionState: PanelInteractionState) {
        self.store = store
        self.interactionState = interactionState
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("新增在投 / 返修截止日", systemImage: "pencil.and.outline")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(GlassTheme.textPrimary)
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        store.isShowingAddRevision = false
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(GlassTheme.textMuted)
                }
                .buttonStyle(.plain)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 11) {
                    venueInputSection
                    titleInputSection
                    rankSelectorSection
                    stageSelectorSection
                    dateSelectorSection
                    notesInputSection
                }
            }

            footerButtons
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            interactionState.resetRevisionDraft(from: store)
            interactionState.focusWindowForTextInput()
        }
    }

    private var venueInputSection: some View {
        fieldGroup(label: "目标期刊 / 会议简称") {
            TextField("例如 TOSEM / TSE / EMSE / ICSE", text: $interactionState.draftVenueAbbr)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(GlassTheme.textPrimary)
                .padding(8)
                .background(glassInputBackground)
                .onTapGesture { interactionState.focusWindowForTextInput() }
                .onChange(of: interactionState.draftVenueAbbr) { _, val in
                    let trimmed = val.trimmingCharacters(in: .whitespaces)
                    if let match = store.allVenueSuggestions.first(where: {
                        $0.abbr.caseInsensitiveCompare(trimmed) == .orderedSame
                    }) {
                        interactionState.draftDomain = match.domain
                        interactionState.draftRank = match.rank
                    }
                }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(venuePresets, id: \.self) { preset in
                        venuePresetChip(preset)
                    }
                }
            }
        }
    }

    private func venuePresetChip(_ preset: String) -> some View {
        let isSelected = interactionState.draftVenueAbbr == preset
        return Button(preset) {
            interactionState.draftVenueAbbr = preset
        }
        .buttonStyle(.plain)
        .font(.system(size: 10, weight: .semibold))
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .foregroundStyle(isSelected ? GlassTheme.emerald : GlassTheme.textSecondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            Capsule().fill(isSelected ? GlassTheme.emerald.opacity(0.16) : Color.white.opacity(0.06))
        )
    }

    private var titleInputSection: some View {
        fieldGroup(label: "论文简称 / 稿件标题") {
            TextField("例如 LLM-based Fault Localization", text: $interactionState.draftPaperTitle)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(GlassTheme.textPrimary)
                .padding(8)
                .background(glassInputBackground)
                .onTapGesture { interactionState.focusWindowForTextInput() }
        }
    }

    private var rankSelectorSection: some View {
        fieldGroup(label: "CCF 等级") {
            HStack(spacing: 5) {
                ForEach(CCFRank.standardTiers) { r in
                    let selected = interactionState.draftRank == r
                    let color = GlassTheme.rankColor(r)
                    Button("CCF \(r.rawValue)") {
                        interactionState.draftRank = r
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .bold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(selected ? color : GlassTheme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4.5)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(selected ? color.opacity(0.18) : Color.white.opacity(0.06))
                    )
                }
            }
        }
    }

    private var stageSelectorSection: some View {
        fieldGroup(label: "阶段类型") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(stagePresets, id: \.self) { st in
                        let selected = interactionState.draftStageLabel == st
                        Button(st) {
                            interactionState.draftStageLabel = st
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(selected ? GlassTheme.emerald : GlassTheme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4.5)
                        .background(
                            Capsule().fill(selected ? GlassTheme.emerald.opacity(0.18) : Color.white.opacity(0.06))
                        )
                    }
                }
            }
        }
    }

    private var dateSelectorSection: some View {
        fieldGroup(label: "截止日期与时间（本地时区）") {
            DatePicker(
                "",
                selection: $interactionState.draftDeadlineDate,
                in: Date()...,
                displayedComponents: [.date, .hourAndMinute]
            )
            .labelsHidden()
            .colorScheme(.dark)
        }
    }

    private var notesInputSection: some View {
        fieldGroup(label: "稿件编号 / 审稿意见备忘（可选）") {
            TextField("例如 TOSEM-2026-0412，需补充 RQ3 消融实验", text: $interactionState.draftNotes)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(GlassTheme.textPrimary)
                .padding(8)
                .background(glassInputBackground)
                .onTapGesture { interactionState.focusWindowForTextInput() }
        }
    }

    private var footerButtons: some View {
        HStack(spacing: 8) {
            Button("取消") {
                store.isShowingAddRevision = false
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(GlassTheme.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.07)))

            Button("保存并开启提醒") {
                let cleanVenue = interactionState.draftVenueAbbr.trimmingCharacters(in: .whitespacesAndNewlines)
                let cleanTitle = interactionState.draftPaperTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                let finalVenue = cleanVenue.isEmpty ? "TOSEM" : cleanVenue
                let finalTitle = cleanTitle.isEmpty ? "\(finalVenue) 在投论文" : cleanTitle

                let task = CustomRevisionTask(
                    title: finalTitle,
                    venueAbbr: finalVenue,
                    domain: interactionState.draftDomain,
                    rank: interactionState.draftRank,
                    stageLabel: interactionState.draftStageLabel,
                    deadline: interactionState.draftDeadlineDate,
                    notes: interactionState.draftNotes
                )
                store.addRevisionTask(task)
                store.isShowingAddRevision = false
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Color(red: 0.04, green: 0.14, blue: 0.06))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(GlassTheme.emerald))
        }
    }

    private func fieldGroup<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(GlassTheme.textSecondary)
            content()
        }
    }

    private var glassInputBackground: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(Color.white.opacity(0.07))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
            )
    }
}

// MARK: - Preferences & Notification Settings Glass Overlay

public struct SettingsOverlayView: View {
    @ObservedObject public var store: CCFDataStore
    @ObservedObject public var interactionState: PanelInteractionState

    public init(store: CCFDataStore, interactionState: PanelInteractionState) {
        self.store = store
        self.interactionState = interactionState
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("偏好设置与通知配置", systemImage: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(GlassTheme.textPrimary)
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        store.isShowingSettings = false
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(GlassTheme.textMuted)
                }
                .buttonStyle(.plain)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 13) {
                    edgeSnapAndAutoHideSection
                    pinModeSection
                    glassOpacitySection
                    sePriorityToggle
                    reminderSettingsSection
                }
            }

            Divider().overlay(Color.white.opacity(0.10))

            HStack {
                Text("全局唤出快捷键：⌘⇧D")
                    .font(.system(size: 10.5))
                    .foregroundStyle(GlassTheme.textMuted)
                Spacer()
                Button("退出应用") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(GlassTheme.urgentCoral)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var edgeSnapAndAutoHideSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("屏幕左右贴边吸附与自动隐藏")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(GlassTheme.textSecondary)

            HStack(spacing: 6) {
                Button {
                    interactionState.snapToEdge(.left, animated: true)
                } label: {
                    edgeSnapButtonLabel(
                        title: "⇤ 贴左边缘",
                        selected: store.preferences.edgeDockSide == .left
                    )
                }
                .buttonStyle(.plain)

                Button {
                    interactionState.snapToEdge(.right, animated: true)
                } label: {
                    edgeSnapButtonLabel(
                        title: "贴右边缘 ⇥",
                        selected: store.preferences.edgeDockSide == .right
                    )
                }
                .buttonStyle(.plain)

                Button {
                    interactionState.tuckToDockedEdge()
                    store.isShowingSettings = false
                } label: {
                    edgeSnapButtonLabel(title: "缩回侧边", selected: false)
                }
                .buttonStyle(.plain)
            }

            Toggle(isOn: $store.preferences.autoHideWhenDocked) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("贴边时鼠标离开自动缩回边缘")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(GlassTheme.textPrimary)
                    Text("缩回为屏幕边缘细玻璃条，鼠标移至屏幕边缘即自动滑出")
                        .font(.system(size: 10))
                        .foregroundStyle(GlassTheme.textMuted)
                }
            }
            .toggleStyle(.switch)
            .tint(GlassTheme.emerald)
            .onChange(of: store.preferences.autoHideWhenDocked) { _, enabled in
                if enabled && store.preferences.edgeDockSide == .none {
                    interactionState.snapToEdge(interactionState.flipDetailToLeft ? .right : .left, animated: true, showFeedback: false)
                }
            }
        }
    }

    private func edgeSnapButtonLabel(title: String, selected: Bool) -> some View {
        Text(title)
            .font(.system(size: 10.8, weight: selected ? .bold : .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.9)
            .foregroundStyle(selected ? GlassTheme.emerald : GlassTheme.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? GlassTheme.emerald.opacity(0.16) : Color.white.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                selected ? GlassTheme.emerald.opacity(0.45) : Color.white.opacity(0.14),
                                lineWidth: 0.8
                            )
                    )
            )
    }

    private var pinModeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("桌面窗口停靠模式")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(GlassTheme.textSecondary)

            ForEach(WindowPinMode.allCases) { mode in
                let selected = store.preferences.windowPinMode == mode
                Button {
                    store.preferences.windowPinMode = mode
                    interactionState.panel?.applyPinMode(mode)
                } label: {
                    HStack {
                        Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(selected ? GlassTheme.emerald : GlassTheme.textMuted)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(mode.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(GlassTheme.textPrimary)
                            Text(mode.subtitle)
                                .font(.system(size: 10))
                                .foregroundStyle(GlassTheme.textMuted)
                        }
                        Spacer()
                    }
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(selected ? GlassTheme.emerald.opacity(0.12) : Color.white.opacity(0.05))
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var glassOpacitySection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("毛玻璃烟熏底色浓度")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(GlassTheme.textSecondary)
                Spacer()
                Text("\(Int(store.preferences.glassDarkness * 100))%")
                    .font(.system(size: 11, design: .rounded).monospacedDigit())
                    .foregroundStyle(GlassTheme.emerald)
            }
            Slider(value: $store.preferences.glassDarkness, in: 0.18...0.78)
                .tint(GlassTheme.emerald)
        }
    }

    private var sePriorityToggle: some View {
        Toggle(isOn: $store.preferences.prioritizeSE) {
            VStack(alignment: .leading, spacing: 1) {
                Text("同时间窗口优先置顶 SE 软工条目")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GlassTheme.textPrimary)
                Text("开启全 10 类学科时，相近截稿期内优先排前软件工程会议/期刊")
                    .font(.system(size: 10))
                    .foregroundStyle(GlassTheme.textMuted)
            }
        }
        .toggleStyle(.switch)
        .tint(GlassTheme.emerald)
    }

    private var reminderSettingsSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("系统通知提前提醒天数")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(GlassTheme.textSecondary)

            HStack(spacing: 5) {
                ForEach([30, 14, 7, 3, 1], id: \.self) { day in
                    let on = store.preferences.reminderLeadDays.contains(day)
                    Button("\(day)天") {
                        if on {
                            store.preferences.reminderLeadDays.removeAll { $0 == day }
                        } else {
                            store.preferences.reminderLeadDays.append(day)
                            store.preferences.reminderLeadDays.sort(by: >)
                        }
                        Task { await store.scheduleSystemNotifications() }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: on ? .bold : .medium, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(on ? GlassTheme.emerald : GlassTheme.textSecondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(
                        Capsule().fill(on ? GlassTheme.emerald.opacity(0.16) : Color.white.opacity(0.06))
                    )
                }
            }

            HStack(spacing: 8) {
                Button {
                    Task {
                        let sample = store.menuBarSummaryText
                        let msg = await NotificationScheduler.shared.sendTestNotification(
                            sampleText: "当前最近监控节点：\(sample) · 点击状态栏或按 ⌘⇧D 随时查看"
                        )
                        store.showToast(msg)
                    }
                } label: {
                    Label("发送测试通知", systemImage: "bell.badge")
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(GlassTheme.emerald)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 9)
                                .fill(GlassTheme.emerald.opacity(0.14))
                        )
                }
                .buttonStyle(.plain)

                Button {
                    exportAllWatchedICS()
                } label: {
                    Label("导出关注 .ics", systemImage: "calendar")
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(GlassTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 9)
                                .fill(Color.white.opacity(0.08))
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func exportAllWatchedICS() {
        let targets = (store.overviewItems + store.personalRevisionItems).filter {
            $0.targetDate != nil && (store.isWatched($0) || $0.category == .personalRevision)
        }
        guard !targets.isEmpty else {
            store.showToast("暂无含具体截止日期的已关注条目")
            return
        }
        let ics = CalendarExportService.generateICS(for: targets)
        let savePanel = NSSavePanel()
        savePanel.nameFieldStringValue = "CCFGlass-Watchlist.ics"
        savePanel.allowedContentTypes = [UTType(filenameExtension: "ics") ?? .plainText]
        NSApp.activate(ignoringOtherApps: true)
        if savePanel.runModal() == .OK, let url = savePanel.url {
            try? ics.data(using: .utf8)?.write(to: url, options: .atomic)
            store.showToast("已导出 \(targets.count) 个节点至 \(url.lastPathComponent)")
        }
    }
}

// MARK: - Screen-Edge Tucked Frosted Emerald Peek Handle

public struct EdgePeekHandleView: View {
    @ObservedObject public var store: CCFDataStore
    @ObservedObject public var interactionState: PanelInteractionState

    public init(store: CCFDataStore, interactionState: PanelInteractionState) {
        self.store = store
        self.interactionState = interactionState
    }

    public var body: some View {
        let onRight = interactionState.flipDetailToLeft
        let hasUrgent = store.urgentBadgeCount > 0
        let anticipating = interactionState.edgePeekAnticipation
        let peekShift: CGFloat = anticipating ? (onRight ? -5.0 : 5.0) : 0.0

        Button {
            interactionState.untuckFromEdge()
        } label: {
            GlassIslandContainer(
                cornerRadius: 11,
                darkness: min(0.62, store.preferences.glassDarkness + 0.14),
                accentRimColor: anticipating ? GlassTheme.emerald : nil
            ) {
                VStack(spacing: 10) {
                    Circle()
                        .fill(hasUrgent ? GlassTheme.urgentCoral : GlassTheme.emerald)
                        .frame(width: 6.5, height: 6.5)
                        .shadow(color: hasUrgent ? GlassTheme.urgentCoral : GlassTheme.emerald, radius: anticipating ? 6 : 3)

                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [GlassTheme.emerald, GlassTheme.emeraldDeep],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: anticipating ? 4.5 : 3.5, height: anticipating ? 56 : 46)
                        .shadow(color: GlassTheme.emerald.opacity(anticipating ? 0.75 : 0.25), radius: 5)

                    Image(systemName: onRight ? "chevron.left" : "chevron.right")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(anticipating ? GlassTheme.emerald : GlassTheme.textPrimary)
                }
                .frame(width: anticipating ? 21 : 17, height: 132)
            }
        }
        .buttonStyle(.plain)
        .offset(x: peekShift)
        .onHover { inside in
            if inside {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 120_000_000)
                    interactionState.untuckFromEdge(fromHover: true)
                }
            }
        }
        .help("鼠标移入或点击展开 CCFGlass")
    }
}
