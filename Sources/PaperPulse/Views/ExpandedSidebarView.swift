import SwiftUI
import AppKit
import UniformTypeIdentifiers
import PaperPulseCore

public struct ExpandedSidebarView: View {
    @ObservedObject public var store: CCFDataStore
    @ObservedObject public var interactionState: PanelInteractionState
    @Namespace private var hoverNamespace
    @FocusState private var isSearchFocused: Bool

    public init(store: CCFDataStore, interactionState: PanelInteractionState) {
        self.store = store
        self.interactionState = interactionState
    }

    public var body: some View {
        GlassIslandContainer(
            cornerRadius: 20,
            darkness: store.preferences.glassDarkness,
            accentRimColor: store.activeSprint != nil ? GlassTheme.lockAmber : GlassTheme.emerald
        ) {
            ZStack {
                VStack(alignment: .leading, spacing: 0) {
                    // Top Center Drag Pill Indicator
                    HStack {
                        Spacer()
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(0.24))
                            .frame(width: 36, height: 3.5)
                        Spacer()
                    }
                    .padding(.top, 7)
                    .help("按住面板任意空白处拖拽移动，拖至屏幕左右边缘自动磁吸")

                    headerBar

                    if store.isShowingCalendarView {
                        Divider()
                            .overlay(Color.white.opacity(0.09))

                        AcademicCalendarPulseView(store: store, interactionState: interactionState)
                            .transition(.opacity)
                    } else {
                        searchAndQuickCommandBar
                            .padding(.horizontal, 14)
                            .padding(.bottom, 9)

                        quickFilterStrip
                            .padding(.horizontal, 14)
                            .padding(.bottom, 9)

                        if store.isShowingDomainPopover {
                            domainFilterMatrix
                                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                                .background(
                                    GeometryReader { geo in
                                        Color.clear.preference(
                                            key: DomainPopoverMenuRectKey.self,
                                            value: geo.frame(in: .named("WindowCanvas"))
                                        )
                                    }
                                )
                                .padding(.horizontal, 14)
                                .padding(.bottom, 9)
                        }

                        Divider()
                            .overlay(Color.white.opacity(0.09))

                        // Main Accordion Scroll List (Domain Matrix stays frozen above Divider; Active Sprint HUD scrolls cleanly with list)
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 6) {
                                if let sprint = store.activeSprint {
                                    activeSprintCabinHUD(sprint)
                                        .padding(.horizontal, 12)
                                        .padding(.top, 2)
                                        .transition(.opacity.combined(with: .move(edge: .top)))
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    ForEach(SidebarSection.allCases) { section in
                                        accordionSectionView(section)
                                    }
                                }
                            }
                            .padding(.vertical, 8)
                        }
                    }

                    Divider()
                        .overlay(Color.white.opacity(0.09))

                    bottomActionStrip
                }
                .opacity((store.isShowingAddRevision || store.isShowingSettings) ? 0.0 : 1.0)
                .allowsHitTesting(!(store.isShowingAddRevision || store.isShowingSettings))

                // Inline Glass Overlays (inherit clean frosted glass background directly without underlying list ghosting)
                if store.isShowingAddRevision {
                    AddRevisionOverlayView(store: store, interactionState: interactionState)
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                } else if store.isShowingSettings {
                    SettingsOverlayView(store: store, interactionState: interactionState)
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }

                // Floating Emerald Toast Feedback (supports interactive 1-click Undo on destructive actions)
                if let toast = store.toastMessage {
                    VStack {
                        Spacer()
                        HStack(spacing: 6) {
                            Image(systemName: store.canUndoDelete ? "arrow.uturn.backward.circle.fill" : "checkmark.circle.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(store.canUndoDelete ? GlassTheme.lockAmber : GlassTheme.emerald)
                            Text(toast)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .foregroundStyle(GlassTheme.textPrimary)

                            if store.canUndoDelete {
                                Button {
                                    HapticEngine.alignmentClick()
                                    withAnimation(GlassTheme.quintOutAnimation) {
                                        _ = store.undoLastDelete()
                                    }
                                } label: {
                                    Text("撤销 ⌘Z")
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .foregroundStyle(Color(red: 0.04, green: 0.14, blue: 0.06))
                                        .padding(.horizontal, 7.5)
                                        .padding(.vertical, 2.5)
                                        .background(Capsule(style: .continuous).fill(GlassTheme.emerald))
                                }
                                .buttonStyle(GlassPressButtonStyle())
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color(red: 0.05, green: 0.06, blue: 0.07).opacity(0.94))
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(
                                            (store.canUndoDelete ? GlassTheme.lockAmber : GlassTheme.emerald).opacity(0.52),
                                            lineWidth: 0.9
                                        )
                                )
                        )
                        .shadow(color: .black.opacity(0.32), radius: 7, x: 0, y: 3)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 50)
                    }
                    .allowsHitTesting(store.canUndoDelete)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .frame(width: 332, height: 656)
            .overlay(alignment: interactionState.flipDetailToLeft ? .trailing : .leading) {
                if interactionState.previewSnapSide != .none {
                    Capsule()
                        .fill(GlassTheme.emerald)
                        .frame(width: 3.5, height: 220)
                        .shadow(color: GlassTheme.emerald, radius: 8)
                        .padding(.horizontal, 1.5)
                }
            }
        }
        .background(
            Button("") {
                interactionState.focusWindowForTextInput()
                isSearchFocused = true
            }
            .keyboardShortcut("f", modifiers: .command)
            .opacity(0)
        )
        .onChange(of: interactionState.requestSearchFocusToken) { _, _ in
            isSearchFocused = true
        }
    }

    // MARK: - Top Header Bar (with Presentation Privacy Shield, Edge Tuck, Pin, Collapse, Hide)

    private var headerBar: some View {
        let onRight = interactionState.flipDetailToLeft
        let isDocked = store.preferences.edgeDockSide != .none
        let privacyOn = store.isPrivacyMaskActive

        return HStack(spacing: 4) {
            HStack(spacing: 7) {
                LiveECGPulseBadgeView(
                    store: store,
                    interactionState: interactionState,
                    size: 28,
                    cornerRadius: 9
                )

                VStack(alignment: .leading, spacing: 1) {
                    Text("PaperPulse")
                        .font(.system(size: 14.2, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(GlassTheme.textPrimary)
                    Text(store.isShowingCalendarView ? "学术脉搏月历" : domainSubtitleText)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(store.isShowingCalendarView ? GlassTheme.emerald : GlassTheme.textMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 2)
            }
            .frame(height: 32)
            .help("按住拖拽移动；拖到屏幕左右边缘自动吸附")

            // Academic Pulse Calendar Toggle (Watched Conferences & Personal Submissions)
            headerIconButton(
                symbol: "calendar",
                isActive: store.isShowingCalendarView,
                helpText: store.isShowingCalendarView
                    ? "返回分类折叠列表视图"
                    : "打开学术脉搏日历（关注会议全周期 & 个人投稿记录）"
            ) {
                HapticEngine.subtleTick()
                withAnimation(GlassTheme.quintOutAnimation) {
                    store.toggleCalendarView()
                }
            }

            // Group-Meeting Privacy Shield Toggle
            headerIconButton(
                symbol: privacyOn ? "person.badge.shield.checkmark.fill" : "person.badge.shield.checkmark",
                isActive: privacyOn,
                helpText: privacyOn ? "组会防社死隐私保护已开启（隐藏个人在投标题）" : "开启组会投屏隐私保护（外接镜像投屏时也会自动开启）"
            ) {
                HapticEngine.subtleTick()
                store.preferences.presentationPrivacyMode.toggle()
                store.showToast(store.preferences.presentationPrivacyMode ? "🔒 已开启组会投屏隐私保护" : "已关闭组会隐私遮罩")
            }

            // Snap to Edge / Tuck into Edge Tab
            headerIconButton(
                symbol: onRight ? "arrow.right.to.line.compact" : "arrow.left.to.line.compact",
                isActive: isDocked,
                helpText: isDocked ? "缩回为屏幕侧边感应条（鼠标移至屏幕边缘即滑出）" : "吸附到最近的屏幕左/右侧边缘"
            ) {
                if isDocked {
                    interactionState.tuckToDockedEdge()
                } else {
                    interactionState.snapToEdge(onRight ? .right : .left, animated: true)
                }
            }

            // Toggle Desktop Pin vs Always-on-Top
            headerIconButton(
                symbol: store.preferences.windowPinMode == .desktopPinned ? "pin.fill" : "pin",
                isActive: store.preferences.windowPinMode == .desktopPinned,
                helpText: store.preferences.windowPinMode == .desktopPinned
                    ? "当前：钉在桌面壁纸层（点击切换为全局置顶）"
                    : "当前：全局悬浮置顶（点击钉在桌面壁纸层）"
            ) {
                HapticEngine.subtleTick()
                let nextMode: WindowPinMode = (store.preferences.windowPinMode == .desktopPinned)
                    ? .alwaysOnTop
                    : .desktopPinned
                store.preferences.windowPinMode = nextMode
                interactionState.panel?.applyPinMode(nextMode)
                store.showToast("窗口模式：\(nextMode.title)")
            }

            // Collapse Width Button [|]
            headerIconButton(
                symbol: "sidebar.left",
                isActive: false,
                helpText: "收起为微缩环形表盘窄胶囊"
            ) {
                HapticEngine.alignmentClick()
                store.pinnedItem = nil
                store.hoveredItem = nil
                store.isShowingDomainPopover = false
                withAnimation(GlassTheme.quintOutAnimation) {
                    store.isExpanded = false
                }
            }

            // Hide Completely to Menu Bar Button
            headerIconButton(
                symbol: "eye.slash",
                isActive: false,
                helpText: "隐藏插件至顶部状态栏（按 ⌘⇧D 或点击顶部状态栏图标恢复）"
            ) {
                interactionState.hideCompletelyToMenuBar()
            }
        }
        .padding(.horizontal, 13)
        .padding(.top, 7)
        .padding(.bottom, 8)
    }

    private func headerIconButton(
        symbol: String,
        isActive: Bool,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.8, weight: .semibold))
                .foregroundStyle(isActive ? GlassTheme.emerald : GlassTheme.textSecondary)
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isActive ? GlassTheme.emerald.opacity(0.14) : Color.white.opacity(0.06))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(
                                    isActive ? GlassTheme.emerald.opacity(0.42) : Color.white.opacity(0.15),
                                    lineWidth: 0.8
                                )
                        )
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(helpText)
        .help(helpText)
    }

    private var domainSubtitleText: String {
        let count = store.preferences.enabledDomains.count
        if count == CCFDomain.allCases.count {
            return "CCF 全 10 类学科"
        } else if count == 1, let only = store.preferences.enabledDomains.first {
            return "\(only.rawValue) · \(only.shortName)"
        } else {
            return "已选 \(count) 个 CCF 方向"
        }
    }

    // MARK: - Search & One-Line Quick Command Bar ("+ tpami r1 45d")

    private var searchAndQuickCommandBar: some View {
        let isCommandMode = QuickCommandParser.isCommandInput(store.searchText)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: isCommandMode ? "bolt.fill" : "magnifyingglass")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isCommandMode ? GlassTheme.emerald : GlassTheme.textSecondary)

                TextField("搜索会议/期刊，或输入 + tpami r1 45d", text: $store.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(GlassTheme.textPrimary)
                    .focused($isSearchFocused)
                    .onSubmit {
                        if store.executeQuickCommandIfPresent() {
                            HapticEngine.alignmentClick()
                        }
                    }
                    .onChange(of: store.searchText) { _, newValue in
                        store.recomputeAll()
                        if !newValue.isEmpty && !QuickCommandParser.isCommandInput(newValue) {
                            store.expandedSections = Set(SidebarSection.allCases)
                        }
                    }

                if !store.searchText.isEmpty {
                    Button {
                        store.searchText = ""
                        store.recomputeAll()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(GlassTheme.textMuted)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("⌘F")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(GlassTheme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .fill(Color.white.opacity(0.09))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7)
                                )
                        )
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.white.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(
                                isCommandMode || isSearchFocused
                                ? GlassTheme.emerald.opacity(0.58)
                                : Color.white.opacity(0.16),
                                lineWidth: 0.9
                            )
                    )
            )

            // Live Quick Command Preview Pill
            if let preview = store.liveQuickCommandPreview {
                HStack(spacing: 6) {
                    Text(preview.previewDescription)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(GlassTheme.emerald)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("创建 ⏎") {
                        HapticEngine.alignmentClick()
                        store.executeQuickCommandIfPresent()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(Color(red: 0.04, green: 0.14, blue: 0.06))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(GlassTheme.emerald))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5.5)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(GlassTheme.emerald.opacity(0.12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(GlassTheme.emerald.opacity(0.36), lineWidth: 0.8)
                        )
                )
            }
        }
    }

    // MARK: - Active Sprint / 72h Crunch Cabin HUD (with Checklist + Local Paper PDF Page Watcher)

    private func activeSprintCabinHUD(_ sprint: ActiveSprintConfig) -> some View {
        let sprintItem = store.activeSprintItem
        let targetDate = sprintItem?.targetDate

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(GlassTheme.lockAmber)

                Text("冲刺舱 · \(sprint.targetDisplayTitle)")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(GlassTheme.textPrimary)
                    .lineLimit(1)

                Spacer()

                if let targetDate {
                    Text(DeadlineTimeEngine.formatSprintPrecisionCountdown(to: targetDate, from: store.now))
                        .font(.system(size: 11.5, weight: .bold, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.easeOut(duration: 0.18), value: store.now)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(GlassTheme.lockAmber)
                }

                Button {
                    store.activeSprint = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(GlassTheme.textMuted)
                }
                .buttonStyle(.plain)
                .help("退出冲刺舱")
            }

            // Local Compiled Paper PDF Page Watcher Strip
            HStack(spacing: 6) {
                Button {
                    pickLocalPaperPDF()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.richtext")
                            .font(.system(size: 10))
                        if let pdf = store.sprintPDFStatus {
                            Text("\(pdf.fileName) · \(pdf.summaryText)")
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } else {
                            Text("绑定论文 PDF 监测页数")
                                .font(.system(size: 10, weight: .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .foregroundStyle(
                        (store.sprintPDFStatus?.isOverLimit == true)
                        ? GlassTheme.urgentCoral
                        : GlassTheme.emerald
                    )
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(
                                ((store.sprintPDFStatus?.isOverLimit == true) ? GlassTheme.urgentCoral : GlassTheme.emerald)
                                    .opacity(0.13)
                            )
                    )
                }
                .buttonStyle(.plain)

                if store.sprintPDFStatus != nil {
                    HStack(spacing: 3) {
                        Button("−") { store.adjustSprintPageLimit(delta: -1) }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(GlassTheme.textSecondary)
                            .frame(width: 16, height: 16)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                        Button("+") { store.adjustSprintPageLimit(delta: 1) }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(GlassTheme.textSecondary)
                            .frame(width: 16, height: 16)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                    }
                    .help("调整目标页数上限")
                }

                Spacer()

                Text("自检 \(sprint.completedCount)/\(sprint.checklist.count)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(GlassTheme.textSecondary)
            }

            // Smooth Pre-Flight Readiness Progress Bar
            GeometryReader { barGeo in
                let ratio = CGFloat(sprint.completedCount) / CGFloat(max(1, sprint.checklist.count))
                let allDone = sprint.completedCount == sprint.checklist.count
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.09))
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: allDone
                                    ? [GlassTheme.emerald, Color.white.opacity(0.92)]
                                    : [GlassTheme.lockAmber, GlassTheme.emerald],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(4, barGeo.size.width * ratio))
                        .shadow(color: (allDone ? GlassTheme.emerald : GlassTheme.lockAmber).opacity(0.45), radius: 4)
                        .animation(GlassTheme.quintOutAnimation, value: sprint.completedCount)
                }
            }
            .frame(height: 3.5)

            // Compact Checklist Items
            VStack(alignment: .leading, spacing: 3.5) {
                ForEach(sprint.checklist) { chk in
                    Button {
                        HapticEngine.subtleTick()
                        withAnimation(GlassTheme.quintOutAnimation) {
                            store.toggleSprintChecklistItem(chk.id)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: chk.isDone ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 10.5))
                                .foregroundStyle(chk.isDone ? GlassTheme.emerald : GlassTheme.textMuted)
                                .scaleEffect(chk.isDone ? 1.08 : 1.0)
                            Text(chk.title)
                                .font(.system(size: 10.5, weight: chk.isDone ? .regular : .medium))
                                .strikethrough(chk.isDone, color: GlassTheme.emerald.opacity(0.75))
                                .foregroundStyle(chk.isDone ? GlassTheme.textMuted : GlassTheme.textPrimary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.black.opacity(0.28))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            (sprint.completedCount == sprint.checklist.count ? GlassTheme.emerald : GlassTheme.lockAmber).opacity(0.48),
                            lineWidth: 0.95
                        )
                )
        )
    }

    private func pickLocalPaperPDF() {
        let openPanel = NSOpenPanel()
        openPanel.allowedContentTypes = [.pdf]
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = false
        openPanel.allowsMultipleSelection = false
        openPanel.prompt = "绑定监控"
        openPanel.message = "选择本地 LaTeX / Word 编译输出的论文 PDF 文件，每次重编译自动核对页数上限"
        NSApp.activate(ignoringOtherApps: true)
        if openPanel.runModal() == .OK, let url = openPanel.url {
            store.linkLocalPaperPDF(path: url.path)
        }
    }

    // MARK: - CCF Rank & Domain Quick Filter Strip

    private var quickFilterStrip: some View {
        HStack(spacing: 4) {
            let allRanksSelected = store.preferences.enabledRanks.count == 3
            filterChip(label: "全部", isSelected: allRanksSelected, tint: GlassTheme.emerald) {
                store.selectAllRanks()
            }

            ForEach(CCFRank.standardTiers) { rank in
                let selected = store.preferences.enabledRanks.contains(rank) && !allRanksSelected
                filterChip(
                    label: "CCF \(rank.rawValue)",
                    isSelected: selected,
                    tint: GlassTheme.rankColor(rank)
                ) {
                    store.toggleRankFilter(rank)
                }
            }

            Spacer(minLength: 2)

            let domainCount = store.preferences.enabledDomains.count
            let domainPillTitle: String = {
                if domainCount == CCFDomain.allCases.count { return "全10类" }
                if domainCount == 1, let only = store.preferences.enabledDomains.first { return "\(only.rawValue)学科" }
                return "\(domainCount)学科"
            }()

            Button {
                withAnimation(GlassTheme.quintOutAnimation) {
                    store.isShowingDomainPopover.toggle()
                }
            } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(domainPillTitle)
                        .font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(1)
                    Image(systemName: store.isShowingDomainPopover ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(store.isShowingDomainPopover ? GlassTheme.emerald : GlassTheme.textSecondary)
                .padding(.horizontal, 7.5)
                .padding(.vertical, 4)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(store.isShowingDomainPopover ? 0.14 : 0.07))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(
                                    store.isShowingDomainPopover ? GlassTheme.emerald.opacity(0.45) : Color.white.opacity(0.15),
                                    lineWidth: 0.8
                                )
                        )
                )
            }
            .buttonStyle(.plain)
            .background(
                GeometryReader { geo in
                    Color.clear.preference(
                        key: DomainPopoverButtonRectKey.self,
                        value: geo.frame(in: .named("WindowCanvas"))
                    )
                }
            )
        }
    }

    private func filterChip(label: String, isSelected: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 10.5, weight: isSelected ? .bold : .medium, design: .rounded))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(isSelected ? tint : GlassTheme.textSecondary)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 4)
                .background(
                    Capsule(style: .continuous)
                        .fill(isSelected ? tint.opacity(0.16) : Color.white.opacity(0.05))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(isSelected ? tint.opacity(0.48) : Color.white.opacity(0.12), lineWidth: 0.8)
                )
        }
        .buttonStyle(.plain)
    }

    private var domainFilterMatrix: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Text("CCF 10 大学科方向筛选")
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(GlassTheme.textPrimary)
                Spacer(minLength: 2)
                Button("反选") {
                    store.invertDomainSelection()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(GlassTheme.textSecondary)
                .help("反选学科（也可以按住 ⌥ Option 点击或右键任意学科单独聚焦）")

                Text("·").foregroundStyle(GlassTheme.textMuted)

                Button("全选 10 类") {
                    store.enableAllTenDomains()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(GlassTheme.emerald)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                ForEach(CCFDomain.allCases) { dom in
                    let on = store.preferences.enabledDomains.contains(dom)
                    Button {
                        if NSEvent.modifierFlags.contains(.option) {
                            store.focusOnlyDomain(dom)
                        } else {
                            store.toggleDomain(dom)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 10.5))
                                .foregroundStyle(on ? GlassTheme.emerald : GlassTheme.textMuted)
                            Text("\(dom.rawValue) \(dom.shortName)")
                                .font(.system(size: 10.5, weight: on ? .semibold : .regular))
                                .foregroundStyle(on ? GlassTheme.textPrimary : GlassTheme.textSecondary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4.5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(on ? GlassTheme.emerald.opacity(0.11) : Color.white.opacity(0.04))
                        )
                    }
                    .buttonStyle(.plain)
                    .help("点击勾选/取消；按住 ⌥ Option 点击或右键可单独仅看「\(dom.rawValue) \(dom.shortName)」")
                    .contextMenu {
                        Button("仅看 \(dom.rawValue) \(dom.shortName)") {
                            store.focusOnlyDomain(dom)
                        }
                        Button("全选全部 10 类学科") {
                            store.enableAllTenDomains()
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.black.opacity(0.28))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                )
        )
    }

    // MARK: - Accordion Section & Temporal Horizon Optical Spine

    @ViewBuilder
    private func accordionSectionView(_ section: SidebarSection) -> some View {
        let isOpen = store.expandedSections.contains(section)
        let rowKey = "sec-\(section.rawValue)"
        let isHovered = interactionState.hoveredRowID == rowKey
        let isActive = store.activeSection == section
        let items = itemsForSection(section)
        let badge = section == .notifications ? (items.count + store.unreadDiffCount) : items.count

        VStack(alignment: .leading, spacing: 2) {
            Button {
                HapticEngine.subtleTick()
                store.activeSection = section
                withAnimation(GlassTheme.quintOutAnimation) {
                    if isOpen {
                        store.expandedSections.remove(section)
                    } else {
                        store.expandedSections.insert(section)
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: section.symbolName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isActive || isHovered ? GlassTheme.emerald : GlassTheme.textSecondary)
                        .frame(width: 18)

                    Text(section.title)
                        .font(.system(size: 13, weight: isActive ? .semibold : .medium))
                        .lineLimit(1)
                        .foregroundStyle(GlassTheme.textPrimary)

                    Spacer()

                    if section == .overview && store.urgentBadgeCount > 0 {
                        Circle()
                            .fill(GlassTheme.urgentCoral)
                            .frame(width: 6, height: 6)
                            .shadow(color: GlassTheme.urgentCoral.opacity(0.7), radius: 3)
                    } else if badge > 0 {
                        EmeraldCountBadge(count: badge)
                    }

                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(GlassTheme.textMuted)
                }
                .padding(.horizontal, 12)
                .frame(height: 35)
                .background(
                    ZStack {
                        if isHovered || (isActive && interactionState.hoveredRowID == nil) {
                            slidingFrostedPill
                        }
                    }
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .onHover { inside in
                interactionState.handleRowHoverChanged(
                    inside: inside,
                    rowKey: rowKey,
                    item: nil,
                    horizonDays: nil,
                    in: store
                )
            }

            // V2 Temporal Horizon Optical Spine + Sub-Tree
            if isOpen {
                HStack(alignment: .top, spacing: 0) {
                    temporalHorizonSpine(for: section, itemCount: items.count)
                        .padding(.leading, 14)

                    VStack(alignment: .leading, spacing: 3) {
                        if section == .overview {
                            watchedCalendarQuickBar
                        }

                        if section == .notifications && !store.diffNotices.filter({ !$0.isRead }).isEmpty {
                            unreadDiffBanner
                        }

                        if section == .journals {
                            journalSubTabSelector
                        }

                        if section == .revisions {
                            revisionsHeaderControls
                        }

                        if items.isEmpty {
                            emptySectionHint(for: section)
                        } else {
                            let isSearching = !store.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                && !QuickCommandParser.isCommandInput(store.searchText)
                            let isShowingAll = store.showAllItemsInSections.contains(section) || isSearching
                            let defaultCap = 50
                            let displayed = isShowingAll ? items : Array(items.prefix(defaultCap))
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(displayed) { item in
                                    venueTreeRow(item: item, section: section)
                                }
                            }
                            .background(
                                ZStack {
                                    if let activeHoverKey = interactionState.hoveredRowID,
                                       activeHoverKey.hasPrefix("\(section.rawValue)-") {
                                        slidingFrostedPill
                                            .matchedGeometryEffect(
                                                id: activeHoverKey,
                                                in: hoverNamespace,
                                                properties: .frame,
                                                isSource: false
                                            )
                                            .allowsHitTesting(false)
                                    }
                                }
                            )
                            if items.count > defaultCap && !isSearching {
                                Button {
                                    HapticEngine.subtleTick()
                                    withAnimation(.easeOut(duration: 0.18)) {
                                        if store.showAllItemsInSections.contains(section) {
                                            store.showAllItemsInSections.remove(section)
                                        } else {
                                            store.showAllItemsInSections.insert(section)
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(isShowingAll ? "收起列表（仅看前 \(defaultCap) 项）" : "展开全部 \(items.count) 项")
                                        Image(systemName: isShowingAll ? "chevron.up" : "chevron.down")
                                            .font(.system(size: 8.5, weight: .bold))
                                    }
                                    .font(.system(size: 10.2, weight: .semibold))
                                    .foregroundStyle(GlassTheme.emerald)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.04)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 10)
                    .padding(.vertical, 3)
                }
                .transition(.opacity)
            }
        }
    }

    /// 非线性时间引力光纤刻度轴（7d · 30d · 90d），带鼠标游标联动光点
    private func temporalHorizonSpine(for section: SidebarSection, itemCount: Int) -> some View {
        let showTicks = itemCount >= 4 && !(section == .journals && interactionState.journalSubTab == 1)

        return GeometryReader { geo in
            let h = max(geo.size.height, 24)
            let spanH = min(max(h, 80), 260)
            ZStack(alignment: .top) {
                // Optical fiber core line
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                GlassTheme.urgentCoral.opacity(0.38),
                                GlassTheme.emerald.opacity(0.32),
                                Color.white.opacity(0.08)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 1.2, height: h)
                    .offset(x: 8)

                if showTicks {
                    horizonTick(label: "7d", y: min(spanH - 14, 18), color: GlassTheme.urgentCoral)
                    if h > 110 {
                        horizonTick(label: "30d", y: min(spanH - 16, spanH * 0.44), color: GlassTheme.emerald)
                    }
                    if h > 200 {
                        horizonTick(label: "90d", y: min(spanH - 16, spanH * 0.80), color: GlassTheme.rankCCyan)
                    }

                    // Live sliding optical caliper bead mapped to hovered or pinned item's remaining days
                    let activeHorizonDays: Double? = {
                        if let days = interactionState.hoveredRowHorizonDays,
                           interactionState.hoveredRowID?.hasPrefix("\(section.rawValue)-") == true {
                            return days
                        }
                        if interactionState.hoveredRowID == nil,
                           let inspected = store.inspectedItem,
                           let target = inspected.targetDate,
                           itemsForSection(section).contains(where: { $0.id == inspected.id }) {
                            return max(0.0, target.timeIntervalSince(store.now) / 86400.0)
                        }
                        return nil
                    }()

                    if let days = activeHorizonDays {
                        let norm = min(1.0, max(0.0, log(max(1.0, days + 1.0)) / log(120.0)))
                        let beadY = 12.0 + CGFloat(norm) * max(10.0, spanH - 24.0)
                        Circle()
                            .fill(days <= 7.0 ? GlassTheme.urgentCoral : GlassTheme.emerald)
                            .frame(width: 6.5, height: 6.5)
                            .shadow(color: days <= 7.0 ? GlassTheme.urgentCoral : GlassTheme.emerald, radius: 5.5)
                            .offset(x: 8, y: beadY)
                            .animation(GlassTheme.quintOutAnimation, value: beadY)
                    }
                }
            }
        }
        .frame(width: 24)
    }

    private func horizonTick(label: String, y: CGFloat, color: Color) -> some View {
        HStack(spacing: 1.5) {
            Text(label)
                .font(.system(size: 7.5, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(color.opacity(0.78))
            Rectangle()
                .fill(color.opacity(0.55))
                .frame(width: 4, height: 1)
        }
        .offset(x: -1, y: y)
    }

    private var slidingFrostedPill: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.14),
                        Color.white.opacity(0.05)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.32),
                                Color.white.opacity(0.08)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
            )
    }

    // MARK: - Venue Row with Optical Edge Caustics (Replacing Heavy Red Boxes) & Hard Abstract Lock Warning

    @ViewBuilder
    private func venueTreeRow(item: TrackedDisplayItem, section: SidebarSection) -> some View {
        let rowKey = "\(section.rawValue)-\(item.id)"
        let isHovered = interactionState.hoveredRowID == rowKey
        let isPinned = store.pinnedItem?.id == item.id
        let urgent = DeadlineTimeEngine.isUrgent(item.targetDate, from: store.now)
        let hardAbsLock = DeadlineTimeEngine.hasHardAbstractLockWarning(item, from: store.now)
        let isSprinting = store.isSprinting(item)
        let maskPersonal = store.isPrivacyMaskActive && item.category == .personalRevision

        let watched = store.isWatched(item)
        let supportsQuickWatch = item.category != .personalRevision
        let watchVisible = supportsQuickWatch && (watched || isHovered)

        HStack(spacing: 5) {
            Button {
                HapticEngine.subtleTick()
                let wasCardVisible = (store.inspectedItem != nil)
                withAnimation(.easeOut(duration: 0.18)) {
                    if store.pinnedItem?.id == item.id {
                        store.pinnedItem = nil
                    } else {
                        store.pinnedItem = item
                        interactionState.triggerDetailChoreography(
                            for: item.id,
                            wasCardAlreadyVisible: wasCardVisible
                        )
                    }
                }
            } label: {
                HStack(spacing: 7) {
                    CCFRankBadge(rank: item.rank)

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 4) {
                            Text(item.abbr)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(GlassTheme.textPrimary)
                                .lineLimit(1)

                            if let yr = item.yearLabel {
                                Text("'\(yr.suffix(2))")
                                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(GlassTheme.textMuted)
                            }

                            if isSprinting {
                                Image(systemName: "flame.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(GlassTheme.lockAmber)
                            }

                            if hardAbsLock {
                                Text("摘要锁")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(GlassTheme.lockAmber)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 0.5)
                                    .background(Capsule().fill(GlassTheme.lockAmber.opacity(0.16)))
                            } else if item.isExtended {
                                Text("延期")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(GlassTheme.emerald)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 0.5)
                                    .background(Capsule().fill(GlassTheme.emerald.opacity(0.16)))
                            }
                        }

                        Text(maskPersonal ? "🔒 在投稿件（组会隐私保护中）" : rowSubtitle(for: item))
                            .font(.system(size: 10, weight: .regular))
                            .foregroundStyle(GlassTheme.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    // Optical Caustic Countdown Readout (crisp high-contrast numerals + micro status dot instead of heavy red fill)
                    if let target = item.targetDate {
                        HStack(spacing: 4.5) {
                            if urgent || hardAbsLock {
                                Circle()
                                    .fill(hardAbsLock ? GlassTheme.lockAmber : GlassTheme.urgentCoral)
                                    .frame(width: 5, height: 5)
                                    .shadow(color: hardAbsLock ? GlassTheme.lockAmber : GlassTheme.urgentCoral, radius: 3)
                            }

                            Text(DeadlineTimeEngine.formatCompactCountdown(to: target, from: store.now))
                                .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                                .lineLimit(1)
                                .foregroundStyle(
                                    hardAbsLock
                                    ? GlassTheme.lockAmber
                                    : (urgent
                                       ? Color.white
                                       : (item.category == .notificationAndRebuttal ? GlassTheme.emerald : GlassTheme.textPrimary.opacity(0.90)))
                                )
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.white.opacity(urgent ? 0.09 : 0.04))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(
                                            hardAbsLock
                                            ? GlassTheme.lockAmber.opacity(0.48)
                                            : (urgent ? GlassTheme.urgentCoral.opacity(0.45) : Color.white.opacity(0.08)),
                                            lineWidth: 0.8
                                        )
                                )
                        )
                    } else if let work = item.workProject {
                        Text(work.isArchived ? "已归档" : work.currentStatusText)
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(work.isArchived ? GlassTheme.textMuted : (work.isAccepted ? GlassTheme.emerald : GlassTheme.rankCCyan))
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2.5)
                            .background(
                                Capsule(style: .continuous)
                                    .fill((work.isArchived ? Color.white : (work.isAccepted ? GlassTheme.emerald : GlassTheme.rankCCyan)).opacity(0.14))
                            )
                    } else {
                        Text("滚动")
                            .font(.system(size: 10, weight: .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(GlassTheme.textMuted)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if supportsQuickWatch {
                Button {
                    HapticEngine.subtleTick()
                    withAnimation(.easeOut(duration: 0.16)) {
                        store.toggleWatch(item)
                    }
                } label: {
                    Image(systemName: watched ? "star.fill" : "star")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(watched ? GlassTheme.rankAGold : GlassTheme.textMuted)
                        .frame(width: 19, height: 19)
                        .contentShape(Rectangle())
                }
                .buttonStyle(GlassPressButtonStyle())
                .opacity(watchVisible ? 1.0 : 0.0)
                .allowsHitTesting(watchVisible)
                .accessibilityHidden(!watchVisible)
                .help(watched ? "取消关注 \(item.abbr)" : "一键关注 \(item.abbr)")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            ZStack {
                Color.clear
                    .matchedGeometryEffect(id: rowKey, in: hoverNamespace, isSource: true)

                if !isHovered && isPinned {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(GlassTheme.emerald.opacity(0.13))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(GlassTheme.emerald.opacity(0.45), lineWidth: 0.85)
                        )
                } else if !isHovered && urgent {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    GlassTheme.urgentCoral.opacity(0.09),
                                    Color.clear
                                ],
                                startPoint: .leading,
                                endPoint: .center
                            )
                        )
                }
            }
        )
        .padding(.vertical, 1.5)
        .contentShape(Rectangle())
        .onHover { inside in
            let horizonDays = item.targetDate.map { max(0.0, $0.timeIntervalSince(store.now) / 86400.0) }
            interactionState.handleRowHoverChanged(
                inside: inside,
                rowKey: rowKey,
                item: item,
                horizonDays: horizonDays,
                in: store
            )
        }
    }

    private func rowSubtitle(for item: TrackedDisplayItem) -> String {
        switch item.category {
        case .conferenceSubmission, .notificationAndRebuttal:
            if let round = item.roundComment, !round.isEmpty, round.count <= 24 {
                return "\(item.domain.shortName) · \(item.milestoneKind.label) (\(round))"
            }
            return "\(item.domain.shortName) · \(item.milestoneKind.label)"
        case .specialIssueAndJF:
            return item.fullName
        case .coreJournal:
            if !item.openSpecialIssues.isEmpty {
                return "\(item.domain.shortName) · \(item.openSpecialIssues.count) 个开放特刊"
            }
            return "\(item.domain.shortName) · \(item.publisher ?? "核心期刊")"
        case .personalRevision:
            if let work = item.workProject {
                let trailInfo = work.venueTrail.count > 1 ? "[\(work.venueTrailSummary)] " : ""
                return "\(work.currentStatusText) · \(trailInfo)\(work.title)"
            }
            return "\(item.roundComment ?? "返修") · \(item.fullName)"
        }
    }

    private func itemsForSection(_ section: SidebarSection) -> [TrackedDisplayItem] {
        switch section {
        case .overview:
            return store.overviewItems
        case .notifications:
            return store.notificationItems
        case .conferences:
            return store.conferenceItems
        case .journals:
            return interactionState.journalSubTab == 0 ? store.specialIssueItems : store.coreJournalItems
        case .revisions:
            return store.showArchivedWorks
                ? (store.personalRevisionItems + store.archivedWorkItems)
                : store.personalRevisionItems
        }
    }

    private var journalSubTabSelector: some View {
        HStack(spacing: 6) {
            subTabPill(title: "特刊 & JF (\(store.specialIssueItems.count))", index: 0)
            subTabPill(title: "核心刊库 (\(store.coreJournalItems.count))", index: 1)
            Spacer()
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
    }

    private func subTabPill(title: String, index: Int) -> some View {
        let active = interactionState.journalSubTab == index
        return Button {
            HapticEngine.subtleTick()
            withAnimation(.easeOut(duration: 0.18)) {
                interactionState.journalSubTab = index
            }
        } label: {
            Text(title)
                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(active ? GlassTheme.emerald : GlassTheme.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(active ? GlassTheme.emerald.opacity(0.15) : Color.white.opacity(0.05))
                )
        }
        .buttonStyle(.plain)
    }

    private var unreadDiffBanner: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("最新征稿 / 延期动态")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(GlassTheme.emerald)
                Spacer()
                Button("标记已读") {
                    store.markAllDiffNoticesRead()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10))
                .foregroundStyle(GlassTheme.textSecondary)
            }
            ForEach(store.diffNotices.filter { !$0.isRead }.prefix(3)) { diff in
                Text("• \(diff.venueTitle)：\(diff.summary)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(GlassTheme.textPrimary)
                    .lineLimit(2)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(GlassTheme.emerald.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(GlassTheme.emerald.opacity(0.35), lineWidth: 0.8)
                )
        )
    }

    private var watchedCalendarQuickBar: some View {
        Button {
            HapticEngine.subtleTick()
            withAnimation(GlassTheme.quintOutAnimation) {
                store.openCalendarView(scope: .watchedVenues)
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(GlassTheme.rankAGold)
                Text("关注会议日历（摘要 / 全文 / Rebuttal / 放榜）")
                    .font(.system(size: 10.2, weight: .medium))
                    .lineLimit(1)
                    .foregroundStyle(GlassTheme.textSecondary)
                Spacer(minLength: 2)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(GlassTheme.textMuted)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.045))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75)
                    )
            )
        }
        .buttonStyle(.plain)
        .help("在月历网格上查看全部已关注会议与特刊的四阶段时间轴")
    }

    private var revisionsHeaderControls: some View {
        HStack(spacing: 4) {
            Button {
                store.openQuickAddRevision()
            } label: {
                HStack(spacing: 4.5) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(GlassTheme.emerald)
                    Text("新建工作 / 记进展")
                        .font(.system(size: 10.6, weight: .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(GlassTheme.textPrimary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(GlassTheme.emerald.opacity(0.11))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(GlassTheme.emerald.opacity(0.32), lineWidth: 0.8)
                        )
                )
            }
            .buttonStyle(.plain)

            Button {
                HapticEngine.subtleTick()
                withAnimation(GlassTheme.quintOutAnimation) {
                    store.openCalendarView(scope: .personalSubmissions)
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "calendar")
                        .font(.system(size: 9.8, weight: .semibold))
                    Text("投稿日历")
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(GlassTheme.rankCCyan)
                .padding(.horizontal, 7.5)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(GlassTheme.rankCCyan.opacity(0.13))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(GlassTheme.rankCCyan.opacity(0.36), lineWidth: 0.8)
                        )
                )
            }
            .buttonStyle(.plain)
            .help("在月历上查看所有个人科研工作的历史投稿节点、录用纪念日与待办截止日")

            if store.archivedWorkCount > 0 || store.showArchivedWorks {
                Button {
                    HapticEngine.subtleTick()
                    withAnimation(.easeOut(duration: 0.16)) {
                        store.showArchivedWorks.toggle()
                    }
                } label: {
                    Text("已归档 (\(store.archivedWorkCount))")
                        .font(.system(size: 10, weight: store.showArchivedWorks ? .bold : .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(store.showArchivedWorks ? GlassTheme.emerald : GlassTheme.textSecondary)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(store.showArchivedWorks ? GlassTheme.emerald.opacity(0.14) : Color.white.opacity(0.06))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(
                                            store.showArchivedWorks ? GlassTheme.emerald.opacity(0.38) : Color.white.opacity(0.12),
                                            lineWidth: 0.8
                                        )
                                )
                        )
                }
                .buttonStyle(.plain)
                .help(store.showArchivedWorks ? "隐藏已归档工作" : "查看或恢复已归档完结的科研工作")
            }
        }
    }

    private func emptySectionHint(for section: SidebarSection) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(section == .revisions
                 ? "点击上方新建你的某项科研工作，完整记录初投、Rebuttal、转投、返修到录用的每一步历程"
                 : "当前筛选条件下暂无匹配条目")
                .font(.system(size: 10.5))
                .foregroundStyle(GlassTheme.textMuted)

            if section != .revisions && store.hasCustomFilterOrSearch {
                Button {
                    HapticEngine.subtleTick()
                    withAnimation(GlassTheme.quintOutAnimation) {
                        store.resetAllFiltersAndSearch()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 9.2, weight: .bold))
                        Text("一键重置搜索与学科/等级筛选")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(GlassTheme.emerald)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(GlassTheme.emerald.opacity(0.14)))
                }
                .buttonStyle(GlassPressButtonStyle())
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    // MARK: - Bottom Action Strip

    private var bottomActionStrip: some View {
        HStack(spacing: 6) {
            Button {
                HapticEngine.subtleTick()
                withAnimation(GlassTheme.quintOutAnimation) {
                    store.isShowingDomainPopover = false
                    store.isShowingAddRevision = false
                    store.isShowingSettings = true
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11.5))
                    Text("偏好设置")
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(GlassTheme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.05)))
            }
            .buttonStyle(GlassPressButtonStyle())

            Button {
                HapticEngine.subtleTick()
                Task { await store.refreshRemoteFeeds(silent: false) }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 10.8, weight: .semibold))
                        .rotationEffect(.degrees(store.isSyncing ? 360 : 0))
                        .animation(
                            store.isSyncing
                                ? .linear(duration: 0.9).repeatForever(autoreverses: false)
                                : .default,
                            value: store.isSyncing
                        )
                    Text(store.isSyncing ? "同步中..." : "刷新 · \(store.syncStatusLabel)")
                        .font(.system(size: 10.8, weight: .medium))
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(store.isSyncing ? GlassTheme.emerald : GlassTheme.textSecondary)
                .padding(.horizontal, 9.5)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.05)))
            }
            .buttonStyle(GlassPressButtonStyle())
            .help("数据源状态：\(store.syncStatusLabel)，点击立即同步最新 CCF 会议与特刊数据")

            Spacer(minLength: 2)

            Button {
                HapticEngine.subtleTick()
                withAnimation(GlassTheme.quintOutAnimation) {
                    store.openQuickAddRevision()
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(red: 0.04, green: 0.14, blue: 0.06))
                    .frame(width: 27, height: 27)
                    .background(Circle().fill(GlassTheme.emerald))
            }
            .buttonStyle(GlassPressButtonStyle())
            .help("新增在投论文 / 返修截止日")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}
