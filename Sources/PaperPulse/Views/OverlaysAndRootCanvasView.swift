import SwiftUI
import AppKit
import UserNotifications
import UniformTypeIdentifiers
import PaperPulseCore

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

            CelebrationConfettiCanvasView(interactionState: interactionState)
        }
        .environment(\.panelInteractionState, interactionState)
        .onChange(of: store.celebrationBurstToken) { _, token in
            if token > 0 {
                interactionState.triggerCelebration(burstToken: token)
            }
        }
        .onChange(of: store.sprintIgnitionToken) { _, token in
            if token > 0 {
                interactionState.triggerSprintIgnition(isAllClear: store.sprintIgnitionIsAllClear)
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
        .onPreferenceChange(DomainPopoverButtonRectKey.self) { rect in
            interactionState.domainPopoverButtonRect = rect
        }
        .onPreferenceChange(DomainPopoverMenuRectKey.self) { rect in
            interactionState.domainPopoverMenuRect = rect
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
            .padding(.top, 38)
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

// MARK: - Research Work & Multi-Stage Submission Journey Glass Form Overlay (100% Domain-Neutral)

public struct AddRevisionOverlayView: View {
    @ObservedObject public var store: CCFDataStore
    @ObservedObject public var interactionState: PanelInteractionState

    public init(store: CCFDataStore, interactionState: PanelInteractionState) {
        self.store = store
        self.interactionState = interactionState
    }

    private var activeWorks: [ResearchWorkProject] {
        store.researchWorks.filter { !$0.isArchived }
    }

    private var editableWorks: [ResearchWorkProject] {
        store.showArchivedWorks ? store.researchWorks : activeWorks
    }

    private var isAppendingMode: Bool {
        interactionState.draftWorkMode == 1 && !activeWorks.isEmpty
    }

    private var isEditingMetadataMode: Bool {
        interactionState.draftWorkMode == 2 && !store.researchWorks.isEmpty
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label(
                    isEditingMetadataMode
                        ? "修改科研工作信息"
                        : (isAppendingMode ? "记录工作新进展 / 转投" : "新建科研工作投稿档案"),
                    systemImage: isEditingMetadataMode
                        ? "pencil.and.outline"
                        : (isAppendingMode ? "point.topleft.down.curvedto.point.bottomright.up" : "doc.badge.plus")
                )
                .font(.system(size: 13.8, weight: .bold, design: .rounded))
                .lineLimit(1)
                .foregroundStyle(GlassTheme.textPrimary)

                Spacer()

                Button {
                    withAnimation(GlassTheme.quintOutAnimation) {
                        store.isShowingAddRevision = false
                        store.editingWorkIDForNewEvent = nil
                        store.editingExistingWorkMetadataID = nil
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(GlassTheme.textMuted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭表单")
            }

            if !activeWorks.isEmpty || isEditingMetadataMode {
                HStack(spacing: 5) {
                    modeTabButton(title: "新建工作", mode: 0)
                    if !activeWorks.isEmpty {
                        modeTabButton(title: "记新进展/转投", mode: 1)
                    }
                    modeTabButton(title: "修改信息", mode: 2)
                }
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    if isEditingMetadataMode {
                        if editableWorks.count > 1 {
                            existingWorkPickerSection
                        }
                        titleInputSection
                        venueInputSection
                        domainSelectorSection
                        rankOnlySelectorSection
                        nextDeadlineSection
                    } else {
                        if isAppendingMode {
                            existingWorkPickerSection
                        } else {
                            titleInputSection
                        }

                        eventKindPickerSection
                        venueInputSection
                        domainSelectorSection
                        rankSelectorSection
                        reviewMetadataSection
                        nextDeadlineSection
                        notesInputSection
                    }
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

    private func modeTabButton(title: String, mode: Int) -> some View {
        let selected = interactionState.draftWorkMode == mode
        return Button {
            HapticEngine.subtleTick()
            withAnimation(GlassTheme.quintOutAnimation) {
                interactionState.draftWorkMode = mode
                if mode == 1 || mode == 2 {
                    let pool = mode == 2 ? store.researchWorks : activeWorks
                    let targetWork = pool.first(where: { $0.id == interactionState.draftSelectedWorkID }) ?? pool.first
                    if let work = targetWork {
                        interactionState.draftSelectedWorkID = work.id
                        interactionState.draftPaperTitle = work.title
                        interactionState.draftVenueAbbr = work.currentVenueAbbr
                        interactionState.draftDomain = work.domain
                        interactionState.draftRank = work.currentRank
                        if mode == 2 {
                            interactionState.draftHasNextDeadline = (work.nextDeadline != nil)
                            if let ddl = work.nextDeadline {
                                interactionState.draftDeadlineDate = ddl
                            }
                        }
                    }
                }
            }
        } label: {
            Text(title)
                .font(.system(size: 11, weight: selected ? .bold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.9)
                .foregroundStyle(selected ? GlassTheme.emerald : GlassTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5.5)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(selected ? GlassTheme.emerald.opacity(0.16) : Color.white.opacity(0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(
                                    selected ? GlassTheme.emerald.opacity(0.45) : Color.white.opacity(0.12),
                                    lineWidth: 0.8
                                )
                        )
                )
        }
        .buttonStyle(.plain)
    }

    private var existingWorkPickerSection: some View {
        let pool = isEditingMetadataMode ? editableWorks : activeWorks
        return fieldGroup(label: isEditingMetadataMode ? "选择要修改的工作档案" : "选择要推进的科研工作") {
            VStack(spacing: 4) {
                ForEach(pool) { work in
                    let selected = interactionState.draftSelectedWorkID == work.id
                    Button {
                        HapticEngine.subtleTick()
                        interactionState.draftSelectedWorkID = work.id
                        interactionState.draftPaperTitle = work.title
                        interactionState.draftVenueAbbr = work.currentVenueAbbr
                        interactionState.draftDomain = work.domain
                        interactionState.draftRank = work.currentRank
                        if isEditingMetadataMode {
                            interactionState.draftHasNextDeadline = (work.nextDeadline != nil)
                            if let ddl = work.nextDeadline {
                                interactionState.draftDeadlineDate = ddl
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                                .font(.system(size: 11))
                                .foregroundStyle(selected ? GlassTheme.emerald : GlassTheme.textMuted)
                            Text(store.isPrivacyMaskActive ? "🔒 \(store.maskedWorkTitle(work.title))" : work.title)
                                .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                                .lineLimit(1)
                                .foregroundStyle(GlassTheme.textPrimary)
                            Spacer(minLength: 4)
                            Text(work.venueTrailSummary)
                                .font(.system(size: 9.8, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(GlassTheme.emerald)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(selected ? GlassTheme.emerald.opacity(0.12) : Color.white.opacity(0.05))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var titleInputSection: some View {
        fieldGroup(label: "科研工作简称 / 论文标题") {
            TextField("例如 GraphRAG: 面向知识密集推理的检索增强", text: $interactionState.draftPaperTitle)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(GlassTheme.textPrimary)
                .padding(8)
                .background(glassInputBackground)
        }
    }

    private var eventKindPickerSection: some View {
        fieldGroup(label: "本次投稿里程碑节点") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(SubmissionEventKind.allCases) { kind in
                        let selected = interactionState.draftEventKind == kind
                        Button {
                            HapticEngine.subtleTick()
                            interactionState.draftEventKind = kind
                            interactionState.draftHasNextDeadline = kind.expectsFollowUpDeadline
                            if kind.expectsFollowUpDeadline {
                                if let sug = store.suggestedDeadline(forVenueAbbr: interactionState.draftVenueAbbr),
                                   (kind == .drafting || kind == .abstractRegistered),
                                   sug > Date() {
                                    interactionState.draftDeadlineDate = sug
                                } else {
                                    interactionState.draftDeadlineDate = Calendar.current.date(
                                        byAdding: .day,
                                        value: kind.defaultFollowUpDays,
                                        to: Date()
                                    ) ?? Date()
                                }
                            }
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: kind.symbolName)
                                    .font(.system(size: 9.5))
                                Text(kind.label)
                                    .font(.system(size: 10.2, weight: selected ? .bold : .regular))
                                    .lineLimit(1)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(selected ? GlassTheme.emerald : GlassTheme.textSecondary)
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 4.5)
                            .background(
                                Capsule().fill(selected ? GlassTheme.emerald.opacity(0.18) : Color.white.opacity(0.06))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var venueInputSection: some View {
        fieldGroup(label: "当前目标会议 / 期刊") {
            TextField("例如 NeurIPS / SIGMOD / ASPLOS / TPAMI", text: $interactionState.draftVenueAbbr)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(GlassTheme.textPrimary)
                .padding(8)
                .background(glassInputBackground)
                .onChange(of: interactionState.draftVenueAbbr) { _, val in
                    let trimmed = val.trimmingCharacters(in: .whitespaces)
                    if let match = store.allVenueSuggestions.first(where: {
                        $0.abbr.caseInsensitiveCompare(trimmed) == .orderedSame
                    }) {
                        interactionState.draftDomain = match.domain
                        interactionState.draftRank = match.rank
                    }
                    if interactionState.draftEventKind == .drafting || interactionState.draftEventKind == .abstractRegistered,
                       let sug = store.suggestedDeadline(forVenueAbbr: trimmed),
                       sug > Date() {
                        interactionState.draftDeadlineDate = sug
                    }
                }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(store.dynamicNeutralVenuePresets, id: \.self) { preset in
                        venuePresetChip(preset)
                    }
                }
            }
        }
    }

    private func venuePresetChip(_ preset: String) -> some View {
        let isSelected = interactionState.draftVenueAbbr.caseInsensitiveCompare(preset) == .orderedSame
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

    private var domainSelectorSection: some View {
        fieldGroup(label: "所属 CCF 学科方向") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4.5) {
                    ForEach(CCFDomain.allCases) { dom in
                        let selected = interactionState.draftDomain == dom
                        Button {
                            HapticEngine.subtleTick()
                            interactionState.draftDomain = dom
                        } label: {
                            Text("\(dom.rawValue) \(dom.shortName)")
                                .font(.system(size: 9.8, weight: selected ? .bold : .regular))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(selected ? GlassTheme.emerald : GlassTheme.textSecondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3.5)
                                .background(
                                    Capsule().fill(selected ? GlassTheme.emerald.opacity(0.18) : Color.white.opacity(0.06))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var rankSelectorSection: some View {
        fieldGroup(label: "CCF 等级与节点发生日期") {
            HStack(spacing: 5) {
                ForEach(CCFRank.standardTiers) { r in
                    let selected = interactionState.draftRank == r
                    let color = GlassTheme.rankColor(r)
                    Button("CCF \(r.rawValue)") {
                        interactionState.draftRank = r
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.2, weight: .bold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(selected ? color : GlassTheme.textSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(selected ? color.opacity(0.18) : Color.white.opacity(0.06))
                    )
                }

                Spacer(minLength: 4)

                DatePicker(
                    "",
                    selection: $interactionState.draftEventDate,
                    displayedComponents: [.date]
                )
                .labelsHidden()
                .colorScheme(.dark)
            }
        }
    }

    private var reviewMetadataSection: some View {
        HStack(spacing: 6) {
            fieldGroup(label: "稿件编号（可选）") {
                TextField("#1402 / TPAMI-26-08", text: $interactionState.draftManuscriptID)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundStyle(GlassTheme.textPrimary)
                    .padding(7)
                    .background(glassInputBackground)
            }

            fieldGroup(label: "审稿评分（可选）") {
                TextField("例如 WA / WR / R", text: $interactionState.draftReviewScores)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundStyle(GlassTheme.textPrimary)
                    .padding(7)
                    .background(glassInputBackground)
            }
        }
    }

    private var rankOnlySelectorSection: some View {
        fieldGroup(label: "当前目标 CCF 等级") {
            HStack(spacing: 5) {
                ForEach(CCFRank.standardTiers) { r in
                    let selected = interactionState.draftRank == r
                    let color = GlassTheme.rankColor(r)
                    Button("CCF \(r.rawValue)") {
                        interactionState.draftRank = r
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.2, weight: .bold))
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
                Spacer(minLength: 0)
            }
        }
    }

    private var nextDeadlineSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            GlassPillSwitch(
                title: "设定下一步截稿 / 返修截止倒计时",
                isOn: $interactionState.draftHasNextDeadline,
                titleFont: .system(size: 11.2, weight: .semibold)
            )

            if interactionState.draftHasNextDeadline {
                DatePicker(
                    "",
                    selection: $interactionState.draftDeadlineDate,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .labelsHidden()
                .colorScheme(.dark)
            }
        }
    }

    private var notesInputSection: some View {
        fieldGroup(label: "审稿意见要点 / 阶段复盘备忘（可选）") {
            TextField("例如 Reviewer 2 建议补充消融实验与统计显著性检验", text: $interactionState.draftNotes)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(GlassTheme.textPrimary)
                .padding(7.5)
                .background(glassInputBackground)
        }
    }

    private var footerButtons: some View {
        HStack(spacing: 8) {
            Button("取消") {
                withAnimation(GlassTheme.quintOutAnimation) {
                    store.isShowingAddRevision = false
                    store.editingWorkIDForNewEvent = nil
                    store.editingExistingWorkMetadataID = nil
                }
            }
            .buttonStyle(GlassPressButtonStyle())
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .foregroundStyle(GlassTheme.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7.5)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.07)))

            Button(isEditingMetadataMode ? "保存修改" : (isAppendingMode ? "记入投稿历程" : "建立工作档案")) {
                HapticEngine.alignmentClick()
                let cleanVenue = interactionState.draftVenueAbbr.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallbackVenue = store.prefilledRevisionVenue.isEmpty
                    ? interactionState.draftDomain.representativeVenueAbbr
                    : store.prefilledRevisionVenue
                let finalVenue = cleanVenue.isEmpty ? fallbackVenue : cleanVenue
                let nextDDL: Date? = interactionState.draftHasNextDeadline ? interactionState.draftDeadlineDate : nil

                if isEditingMetadataMode {
                    let targetWorkID = interactionState.draftSelectedWorkID.isEmpty
                        ? (store.editingExistingWorkMetadataID ?? store.researchWorks.first?.id ?? "")
                        : interactionState.draftSelectedWorkID
                    store.updateResearchWorkMetadata(
                        workID: targetWorkID,
                        title: interactionState.draftPaperTitle,
                        venueAbbr: finalVenue,
                        domain: interactionState.draftDomain,
                        rank: interactionState.draftRank,
                        nextDeadline: nextDDL
                    )
                } else if isAppendingMode {
                    let targetWorkID = interactionState.draftSelectedWorkID.isEmpty
                        ? (activeWorks.first?.id ?? "")
                        : interactionState.draftSelectedWorkID
                    store.appendJourneyEvent(
                        toWorkID: targetWorkID,
                        kind: interactionState.draftEventKind,
                        eventDate: interactionState.draftEventDate,
                        venueAbbr: finalVenue,
                        domain: interactionState.draftDomain,
                        rank: interactionState.draftRank,
                        manuscriptID: interactionState.draftManuscriptID,
                        reviewScores: interactionState.draftReviewScores,
                        note: interactionState.draftNotes,
                        nextDeadline: nextDDL
                    )
                } else {
                    let cleanTitle = interactionState.draftPaperTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalTitle = cleanTitle.isEmpty ? "\(finalVenue) 在研论文工作" : cleanTitle
                    store.createResearchWork(
                        title: finalTitle,
                        venueAbbr: finalVenue,
                        domain: interactionState.draftDomain,
                        rank: interactionState.draftRank,
                        initialKind: interactionState.draftEventKind,
                        eventDate: interactionState.draftEventDate,
                        manuscriptID: interactionState.draftManuscriptID,
                        reviewScores: interactionState.draftReviewScores,
                        note: interactionState.draftNotes,
                        nextDeadline: nextDDL
                    )
                }
                withAnimation(GlassTheme.quintOutAnimation) {
                    store.isShowingAddRevision = false
                    store.editingWorkIDForNewEvent = nil
                    store.editingExistingWorkMetadataID = nil
                }
            }
            .buttonStyle(GlassPressButtonStyle())
            .font(.system(size: 12, weight: .bold))
            .lineLimit(1)
            .foregroundStyle(Color(red: 0.04, green: 0.14, blue: 0.06))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7.5)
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

// MARK: - Preferences & Notification Settings Glass Overlay (100% Domain-Neutral)

public struct SettingsOverlayView: View {
    @ObservedObject public var store: CCFDataStore
    @ObservedObject public var interactionState: PanelInteractionState

    public init(store: CCFDataStore, interactionState: PanelInteractionState) {
        self.store = store
        self.interactionState = interactionState
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 7.5) {
            HStack {
                Label("偏好设置与通知配置", systemImage: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(GlassTheme.textPrimary)
                Spacer()
                Button {
                    withAnimation(GlassTheme.quintOutAnimation) {
                        store.isShowingSettings = false
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(GlassTheme.textMuted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭偏好设置")
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 7.5) {
                    edgeSnapAndAutoHideSection
                    launchAtLoginSection
                    pinModeSection
                    glassOpacitySection
                    dynamicEffectsSection
                    notificationToggleSection
                    reminderSettingsSection
                    workspaceBackupSection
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
        .padding(14.5)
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

            GlassPillSwitch(
                title: "贴边时鼠标离开自动缩回边缘",
                subtitle: "缩回为侧边细玻璃条，移近屏幕边缘即滑出",
                isOn: $store.preferences.autoHideWhenDocked
            )
            .onChange(of: store.preferences.autoHideWhenDocked) { _, enabled in
                if enabled && store.preferences.edgeDockSide == .none {
                    interactionState.snapToEdge(interactionState.flipDetailToLeft ? .right : .left, animated: true, showFeedback: false)
                }
            }
        }
    }

    private var launchAtLoginSection: some View {
        GlassPillSwitch(
            title: "登录系统时自动启动 PaperPulse",
            subtitle: "开机登录后自动在桌面与顶部状态栏恢复学术脉搏监控",
            isOn: Binding(
                get: { store.preferences.launchAtLogin },
                set: { newValue in _ = store.setLaunchAtLogin(newValue) }
            )
        )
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
        VStack(alignment: .leading, spacing: 4.5) {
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
                        VStack(alignment: .leading, spacing: 0.5) {
                            Text(mode.title)
                                .font(.system(size: 11.6, weight: .semibold))
                                .foregroundStyle(GlassTheme.textPrimary)
                            Text(mode.subtitle)
                                .font(.system(size: 9.8))
                                .foregroundStyle(GlassTheme.textMuted)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4.5)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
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

    private var dynamicEffectsSection: some View {
        VStack(alignment: .leading, spacing: 5.5) {
            GlassPillSwitch(
                title: "开启灵动脉搏与光学追光动效",
                subtitle: "心电脉冲、光标玻璃折射与录用礼花（隐藏时 0 功耗）",
                isOn: $store.preferences.enableDynamicEffects
            )

            if store.preferences.enableDynamicEffects {
                HStack(spacing: 6) {
                    Button {
                        store.triggerCelebrationBurst()
                        store.showToast("🎉 录用流光礼花预览 · 祝 Paper 篇篇命中！")
                    } label: {
                        Label("预览录用流光礼花", systemImage: "sparkles")
                            .font(.system(size: 10.8, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(GlassTheme.rankAGold)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(GlassTheme.rankAGold.opacity(0.14))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(GlassTheme.rankAGold.opacity(0.38), lineWidth: 0.8)
                                    )
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        interactionState.triggerSprintIgnition(isAllClear: false)
                        store.showToast("🔥 冲刺舱充能扫光预览")
                    } label: {
                        Label("预览冲刺点火扫光", systemImage: "flame.fill")
                            .font(.system(size: 10.8, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(GlassTheme.lockAmber)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(GlassTheme.lockAmber.opacity(0.13))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(GlassTheme.lockAmber.opacity(0.36), lineWidth: 0.8)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var notificationToggleSection: some View {
        GlassPillSwitch(
            title: "开启已关注与在研节点系统推送提醒",
            subtitle: "按提前天数及截稿前 3 小时自动发送本地通知",
            isOn: $store.preferences.notifyAllWatchedAndRevisions
        )
        .onChange(of: store.preferences.notifyAllWatchedAndRevisions) { _, enabled in
            if enabled {
                Task { await store.scheduleSystemNotifications() }
            } else if NotificationScheduler.shared.isAppBundleAvailable {
                UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
            }
        }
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

    private var workspaceBackupSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("科研档案跨机备份与迁移 (macOS ↔ Windows)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(GlassTheme.textSecondary)

            HStack(spacing: 8) {
                Button {
                    exportWorkspaceBackupJSON()
                } label: {
                    Label("导出备份 (.json)", systemImage: "square.and.arrow.up")
                        .font(.system(size: 11.2, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(GlassTheme.emerald)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(GlassTheme.emerald.opacity(0.14))
                        )
                }
                .buttonStyle(GlassPressButtonStyle())

                Button {
                    importWorkspaceBackupJSON()
                } label: {
                    Label("导入恢复备份", systemImage: "square.and.arrow.down")
                        .font(.system(size: 11.2, weight: .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(GlassTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color.white.opacity(0.08))
                        )
                }
                .buttonStyle(GlassPressButtonStyle())
            }
        }
    }

    private func exportWorkspaceBackupJSON() {
        do {
            let data = try store.exportPortableBackupData()
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyy-MM-dd"
            let savePanel = NSSavePanel()
            savePanel.nameFieldStringValue = "PaperPulse-Backup-\(fmt.string(from: Date())).json"
            savePanel.allowedContentTypes = [.json]
            NSApp.activate(ignoringOtherApps: true)
            if savePanel.runModal() == .OK, let url = savePanel.url {
                try data.write(to: url, options: .atomic)
                store.showToast("已导出完整科研档案至 \(url.lastPathComponent)")
            }
        } catch {
            store.showToast("导出备份失败：\(error.localizedDescription)")
        }
    }

    private func importWorkspaceBackupJSON() {
        let openPanel = NSOpenPanel()
        openPanel.allowedContentTypes = [.json]
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = false
        openPanel.allowsMultipleSelection = false
        openPanel.prompt = "导入恢复"
        NSApp.activate(ignoringOtherApps: true)
        if openPanel.runModal() == .OK, let url = openPanel.url {
            do {
                let data = try Data(contentsOf: url)
                _ = try store.importPortableBackupData(data)
            } catch {
                store.showToast("导入失败：无效的 PaperPulse 备份文件")
            }
        }
    }

    private func exportAllWatchedICS() {
        let targets = store.allWatchedAndPersonalTargets
        guard !targets.isEmpty else {
            store.showToast("暂无含具体截止日期的已关注或在研条目")
            return
        }
        let ics = CalendarExportService.generateICS(for: targets)
        let savePanel = NSSavePanel()
        savePanel.nameFieldStringValue = "PaperPulse-Watchlist.ics"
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
                                colors: anticipating
                                    ? [Color.white.opacity(0.95), GlassTheme.emerald, GlassTheme.emeraldDeep]
                                    : [GlassTheme.emerald, GlassTheme.emeraldDeep],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: anticipating ? 4.5 : 3.5, height: anticipating ? 58 : 46)
                        .shadow(color: GlassTheme.emerald.opacity(anticipating ? 0.85 : 0.25), radius: anticipating ? 7 : 4)
                        .animation(GlassTheme.quintOutAnimation, value: anticipating)

                    Image(systemName: onRight ? "chevron.left" : "chevron.right")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(anticipating ? GlassTheme.emerald : GlassTheme.textPrimary)
                }
                .frame(width: anticipating ? 21 : 17, height: 132)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("展开 PaperPulse 悬浮侧边栏")
        .offset(x: peekShift)
        .onHover { inside in
            interactionState.isHoveringEdgeHandle = inside
            if inside {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 120_000_000)
                    if interactionState.isHoveringEdgeHandle {
                        interactionState.untuckFromEdge(fromHover: true)
                    }
                }
            }
        }
        .help("鼠标移入或点击展开 PaperPulse")
    }
}
