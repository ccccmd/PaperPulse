import AppKit
import Combine
import UniformTypeIdentifiers
import PaperPulseCore

@MainActor
public final class StatusBarController: NSObject {
    private let statusItem: NSStatusItem
    private let store: CCFDataStore
    private let interactionState: PanelInteractionState
    private weak var panel: FloatingGlassPanel?
    private weak var lastInvokedMenuScreen: NSScreen?
    private var cancellables: Set<AnyCancellable> = []

    public init(store: CCFDataStore, interactionState: PanelInteractionState, panel: FloatingGlassPanel) {
        self.store = store
        self.interactionState = interactionState
        self.panel = panel
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        configureButton()
        bindUpdates()

        panel.onRequestContextMenu = { [weak self] event in
            self?.presentPanelContextMenu(with: event)
        }
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        if let img = NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: "PaperPulse")
            ?? NSImage(systemSymbolName: "sparkles.rectangle.stack.fill", accessibilityDescription: "PaperPulse") {
            img.isTemplate = true
            button.image = img
            button.imagePosition = .imageLeading
        }
        button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        button.title = " \(store.menuBarSummaryText)"
        button.target = self
        button.action = #selector(handleStatusBarClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func bindUpdates() {
        store.$overviewItems
            .combineLatest(store.$conferenceItems, store.$now, store.$activeSprint)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _, _ in
                guard let self, let button = self.statusItem.button else { return }
                button.title = " \(self.store.menuBarSummaryText)"
            }
            .store(in: &cancellables)
    }

    private func resolveClickedStatusBarScreen(sender: NSStatusBarButton?) -> NSScreen? {
        NSApp.currentEvent?.window?.screen
            ?? sender?.window?.screen
            ?? PanelInteractionState.resolveScreen(forGlobalPoint: NSEvent.mouseLocation)
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func targetMenuScreen() -> NSScreen? {
        if let last = lastInvokedMenuScreen,
           NSScreen.screens.contains(where: { $0 == last }) {
            return last
        }
        return PanelInteractionState.resolveScreen(forGlobalPoint: NSEvent.mouseLocation)
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        if store.isShowingDomainPopover {
            interactionState.dismissDomainPopoverAnimated()
        }
        let clickedScreen = resolveClickedStatusBarScreen(sender: sender)
        lastInvokedMenuScreen = clickedScreen

        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            let menu = buildControlMenu(forScreen: clickedScreen)
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            interactionState.toggleVisibilityFromShortcutOrMenuBar(onScreen: clickedScreen)
        }
    }

    public func presentPanelContextMenu(with event: NSEvent) {
        guard let panel, let contentView = panel.contentView else { return }
        let clickedScreen = event.window?.screen
            ?? PanelInteractionState.resolveScreen(forGlobalPoint: NSEvent.mouseLocation)
        lastInvokedMenuScreen = clickedScreen
        let menu = buildControlMenu(forScreen: clickedScreen)
        NSMenu.popUpContextMenu(menu, with: event, for: contentView)
    }

    private func buildControlMenu(forScreen screen: NSScreen?) -> NSMenu {
        let menu = NSMenu()

        let decision = interactionState.summonDecision(forTargetScreen: screen)
        let visTitle: String = {
            switch decision {
            case .hideToMenuBar:
                return "隐藏至顶部状态栏 (⌘⇧D)"
            case .summonToScreen(_, let shouldRelocate, _):
                if (panel?.isVisible ?? false) && !interactionState.isEdgeTucked && shouldRelocate {
                    return "移至当前屏幕并显示 (⌘⇧D)"
                }
                return "显示 PaperPulse 悬浮面板 (⌘⇧D)"
            case .none:
                let isHiddenOrTucked = !(panel?.isVisible ?? false) || interactionState.isEdgeTucked
                return isHiddenOrTucked ? "显示 PaperPulse 悬浮面板 (⌘⇧D)" : "隐藏至顶部状态栏 (⌘⇧D)"
            }
        }()
        let visItem = NSMenuItem(
            title: visTitle,
            action: #selector(toggleVisibilityAction),
            keyEquivalent: ""
        )
        visItem.target = self
        menu.addItem(visItem)

        let tuckItem = NSMenuItem(
            title: interactionState.isEdgeTucked ? "从屏幕边缘展开面板" : "缩回为屏幕侧边感应条",
            action: #selector(toggleEdgeTuckAction),
            keyEquivalent: ""
        )
        tuckItem.target = self
        menu.addItem(tuckItem)

        let widthItem = NSMenuItem(
            title: store.isExpanded ? "收起为竖向窄胶囊" : "展开完整侧边栏",
            action: #selector(toggleExpandWidthAction),
            keyEquivalent: ""
        )
        widthItem.target = self
        menu.addItem(widthItem)

        let calendarItem = NSMenuItem(
            title: "📅 学术脉搏日历（关注会议 & 投稿记录）",
            action: #selector(toggleCalendarViewAction),
            keyEquivalent: ""
        )
        calendarItem.target = self
        calendarItem.state = store.isShowingCalendarView ? .on : .off
        menu.addItem(calendarItem)

        menu.addItem(.separator())

        let edgeHeader = NSMenuItem(title: "屏幕边缘吸附", action: nil, keyEquivalent: "")
        edgeHeader.isEnabled = false
        menu.addItem(edgeHeader)

        let snapLeft = NSMenuItem(title: "⇤ 吸附到屏幕左侧边缘", action: #selector(snapLeftAction), keyEquivalent: "")
        snapLeft.target = self
        snapLeft.state = (store.preferences.edgeDockSide == .left) ? .on : .off
        menu.addItem(snapLeft)

        let snapRight = NSMenuItem(title: "⇥ 吸附到屏幕右侧边缘", action: #selector(snapRightAction), keyEquivalent: "")
        snapRight.target = self
        snapRight.state = (store.preferences.edgeDockSide == .right) ? .on : .off
        menu.addItem(snapRight)

        let autoHideItem = NSMenuItem(
            title: "贴边时鼠标离开自动缩回边缘",
            action: #selector(toggleAutoHideDockedAction),
            keyEquivalent: ""
        )
        autoHideItem.target = self
        autoHideItem.state = store.preferences.autoHideWhenDocked ? .on : .off
        menu.addItem(autoHideItem)

        menu.addItem(.separator())

        let modeHeader = NSMenuItem(title: "窗口层级模式", action: nil, keyEquivalent: "")
        modeHeader.isEnabled = false
        menu.addItem(modeHeader)

        for mode in WindowPinMode.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(selectPinMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (store.preferences.windowPinMode == mode) ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let syncItem = NSMenuItem(title: "立即同步最新 CCF 与特刊数据", action: #selector(syncNowAction), keyEquivalent: "r")
        syncItem.target = self
        menu.addItem(syncItem)

        let addRevItem = NSMenuItem(title: "新建科研工作 / 记录投稿历程...", action: #selector(addRevisionAction), keyEquivalent: "n")
        addRevItem.target = self
        menu.addItem(addRevItem)

        let exportItem = NSMenuItem(title: "导出全部关注节点日历 (.ics)...", action: #selector(exportWatchlistICSAction), keyEquivalent: "e")
        exportItem.target = self
        menu.addItem(exportItem)

        let launchAtLoginItem = NSMenuItem(
            title: "登录系统时开机自动启动",
            action: #selector(toggleLaunchAtLoginAction),
            keyEquivalent: ""
        )
        launchAtLoginItem.target = self
        launchAtLoginItem.state = store.preferences.launchAtLogin ? .on : .off
        menu.addItem(launchAtLoginItem)

        let settingsItem = NSMenuItem(title: "偏好设置与学科筛选...", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 PaperPulse", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func toggleVisibilityAction() {
        interactionState.toggleVisibilityFromShortcutOrMenuBar(onScreen: targetMenuScreen())
    }

    @objc private func toggleEdgeTuckAction() {
        let screen = targetMenuScreen()
        if interactionState.isEdgeTucked {
            panel?.orderFrontRegardless()
            interactionState.untuckFromEdge(onScreen: screen)
        } else {
            panel?.orderFrontRegardless()
            interactionState.snapToNearestEdgeAndTuck(onScreen: screen)
        }
    }

    @objc private func toggleExpandWidthAction() {
        let screen = targetMenuScreen()
        interactionState.showPanelFromMenuBarOrHotkey(onScreen: screen)
        store.isShowingDomainPopover = false
        store.isExpanded.toggle()
        if store.isExpanded {
            interactionState.ensureExpandedIslandWithinScreenBounds(onScreen: screen)
        }
    }

    @objc private func toggleCalendarViewAction() {
        let screen = targetMenuScreen()
        interactionState.showPanelFromMenuBarOrHotkey(onScreen: screen)
        store.toggleCalendarView()
        if store.isExpanded {
            interactionState.ensureExpandedIslandWithinScreenBounds(onScreen: screen)
        }
    }

    @objc private func snapLeftAction() {
        let screen = targetMenuScreen()
        interactionState.showPanelFromMenuBarOrHotkey(onScreen: screen, flashLocatorPulse: false)
        interactionState.snapToEdge(.left, onScreen: screen, animated: true)
    }

    @objc private func snapRightAction() {
        let screen = targetMenuScreen()
        interactionState.showPanelFromMenuBarOrHotkey(onScreen: screen, flashLocatorPulse: false)
        interactionState.snapToEdge(.right, onScreen: screen, animated: true)
    }

    @objc private func toggleAutoHideDockedAction() {
        store.preferences.autoHideWhenDocked.toggle()
        if store.preferences.autoHideWhenDocked && store.preferences.edgeDockSide == .none {
            interactionState.snapToEdge(interactionState.flipDetailToLeft ? .right : .left, animated: true, showFeedback: false)
        }
        store.showToast(store.preferences.autoHideWhenDocked ? "已开启：贴边离开时自动缩回边缘" : "已关闭贴边自动缩回")
    }

    @objc private func selectPinMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = WindowPinMode(rawValue: raw) else { return }
        store.preferences.windowPinMode = mode
        panel?.applyPinMode(mode)
        store.showToast("已切换为：\(mode.title)")
    }

    @objc private func syncNowAction() {
        Task { await store.refreshRemoteFeeds(silent: false) }
    }

    @objc private func addRevisionAction() {
        let screen = targetMenuScreen()
        interactionState.showPanelFromMenuBarOrHotkey(onScreen: screen)
        store.openQuickAddRevision()
        interactionState.ensureExpandedIslandWithinScreenBounds(onScreen: screen)
    }

    @objc private func exportWatchlistICSAction() {
        let targets = store.allWatchedAndPersonalTargets
        guard !targets.isEmpty else {
            interactionState.showPanelFromMenuBarOrHotkey(onScreen: targetMenuScreen())
            store.showToast("请先收藏至少一个有截止日期的会议/特刊或建立在研工作")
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

    @objc private func toggleLaunchAtLoginAction() {
        _ = store.setLaunchAtLogin(!store.preferences.launchAtLogin)
    }

    @objc private func openSettingsAction() {
        let screen = targetMenuScreen()
        interactionState.showPanelFromMenuBarOrHotkey(onScreen: screen)
        store.isExpanded = true
        store.isShowingDomainPopover = false
        store.isShowingAddRevision = false
        store.isShowingSettings = true
        interactionState.ensureExpandedIslandWithinScreenBounds(onScreen: screen)
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }
}
