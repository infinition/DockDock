import AppKit
import Combine
import Foundation

@MainActor
public final class DockController: DockContentViewDelegate {
    public let store: DockStore
    public let localizer: Localizer
    public let runningApps: RunningAppsMonitor

    private let gestureEngine: ScrollGestureEngine
    private let panel: DockPanel
    private let contentView: DockContentView
    private let folderStack: FolderStackPanelController
    private let menuBar: MenuBarController
    private var settingsController: SettingsWindowController?
    private var backgroundAppPicker: BackgroundAppPickerPanel?
    private var backgroundApps: [NSRunningApplication] = []
    private var selectedBackgroundAppIndex = 0

    private var cancellables = Set<AnyCancellable>()
    private var workspaceObservers: [NSObjectProtocol] = []
    private var appObservers: [NSObjectProtocol] = []
    private var isDockVisible = false
    private var isModalDialogOpen = false
    private var activeScreen: NSScreen?

    private struct DesktopRestoreSnapshot {
        let hiddenAppPIDs: [pid_t]
        let lastHiddenAppPID: pid_t?
        let previousFrontmostPID: pid_t?
        let minimizedFinderWindows: [AXUIElement]
        let minimizedSystemSettingsWindows: [AXUIElement]
        let finderWasHiddenBeforeHide: Bool
        let finderWasHiddenByDockDock: Bool
    }
    private var desktopRestoreSnapshot: DesktopRestoreSnapshot?

    private var isBackgroundAppPickerActive: Bool {
        backgroundAppPicker?.isVisible == true && !backgroundApps.isEmpty
    }

    public init(store: DockStore = DockStore(), localizer: Localizer = .shared) {
        self.store = store
        self.localizer = localizer
        self.runningApps = RunningAppsMonitor()
        self.gestureEngine = ScrollGestureEngine()
        self.folderStack = FolderStackPanelController()
        self.contentView = DockContentView(store: store, localizer: localizer, runningApps: runningApps)
        self.panel = DockPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 150))
        self.menuBar = MenuBarController(store: store, localizer: localizer)

        panel.contentView = contentView
        contentView.delegate = self

        wireCallbacks()
        observeState()
        gestureEngine.start()
    }

    public func stop() {
        for token in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        workspaceObservers.removeAll()
        for token in appObservers {
            NotificationCenter.default.removeObserver(token)
        }
        appObservers.removeAll()
        folderStack.dismiss()
        backgroundAppPicker?.dismissPicker()
        gestureEngine.stop()
        runningApps.stop()
        store.stopCloudWatcher()
        OverlaySpaceManager.shared.detach(panel)
        panel.orderOut(nil)
        OverlaySpaceManager.shared.release()
    }

    private func wireCallbacks() {
        runningApps.onChange = { [weak self] in
            self?.contentView.refreshRunningIndicators()
        }

        folderStack.onDismiss = { [weak self] in
            self?.gestureEngine.evaluateCursorSafeZone()
        }

        gestureEngine.isDockVisibleProvider = { [weak self] in
            self?.isDockVisible ?? false
        }
        gestureEngine.customDockFrameProvider = { [weak self] in
            guard let self, self.isDockVisible else { return nil }
            let pillInWindow = self.contentView.glassPillFrameInWindow
            let pillInScreen = self.panel.convertToScreen(pillInWindow)
            return pillInScreen.union(self.panel.frame)
        }
        gestureEngine.backgroundAppPickerFrameProvider = { [weak self] in
            guard self?.isBackgroundAppPickerActive == true else { return nil }
            return self?.backgroundAppPicker?.frame
        }
        gestureEngine.activePopoverFrameProvider = { [weak self] in
            self?.folderStack.panelFrame
        }
        gestureEngine.isInteractionActiveProvider = { [weak self] in
            guard let self else { return false }
            return self.contentView.isInteractionActive || self.folderStack.isVisible || self.isModalDialogOpen
        }
        gestureEngine.thresholdsProvider = { [weak self] in
            guard let s = self?.store.settings else { return GestureThresholds() }
            return GestureThresholds(
                verticalThreshold: s.verticalScrollThreshold,
                horizontalThreshold: s.horizontalScrollThreshold,
                backgroundAppPickerHorizontalThreshold: s.backgroundAppPickerHorizontalThreshold,
                naturalHorizontalSwipe: s.naturalHorizontalSwipe,
                invertVerticalReveal: s.invertVerticalReveal,
                scrollDownToShowDesktop: s.scrollDownToShowDesktop,
                scrollUpAgainToFillWindow: s.scrollUpAgainToFillWindow,
                confirmBackgroundAppOnSwipeDown: s.confirmBackgroundAppOnSwipeDown,
                backgroundAppPickerActive: self?.isBackgroundAppPickerActive ?? false
            )
        }
        gestureEngine.autoHideSettingsProvider = { [weak self] in
            guard let s = self?.store.settings else { return (true, 0.5) }
            return (s.autoHideOnMouseLeave, s.hideDelay)
        }

        gestureEngine.onReveal = { [weak self] screen in
            guard let self else { return }
            self.showDock(on: screen)
        }
        gestureEngine.onHide = { [weak self] _ in
            guard let self else { return }
            self.hideDock()
        }
        gestureEngine.onGestureRecognized = { [weak self] _ in
            self?.triggerGestureHaptic()
        }
        gestureEngine.onShowDesktop = { [weak self] in
            guard let self else { return }
            self.showDesktopByHidingApps()
        }
        gestureEngine.onFillActiveWindow = { [weak self] in
            guard let self else { return }
            self.fillActiveWindow()
        }
        gestureEngine.onSwitchDrawer = { [weak self] delta in
            guard let self else { return }
            self.switchDrawer(by: delta)
        }
        gestureEngine.onSelectBackgroundApp = { [weak self] delta in
            guard let self else { return }
            self.selectBackgroundApp(by: delta)
        }
        gestureEngine.onConfirmBackgroundApp = { [weak self] in
            guard let self else { return }
            self.confirmSelectedBackgroundApp()
        }
        gestureEngine.onCancelBackgroundApp = { [weak self] in
            self?.dismissBackgroundAppPicker()
        }

        menuBar.isDockVisibleProvider = { [weak self] in
            self?.isDockVisible ?? false
        }
        menuBar.onToggleDock = { [weak self] in
            guard let self else { return }
            if self.isDockVisible {
                self.hideDock()
            } else {
                let screen = NativeDockGeometry.screen(containing: NSEvent.mouseLocation)
                self.showDock(on: screen)
            }
        }
        menuBar.onSelectDrawer = { [weak self] index in
            guard let self else { return }
            let delta = index - self.store.activeDrawerIndex
            self.store.selectDrawer(at: index)
            if !self.isDockVisible {
                let screen = NativeDockGeometry.screen(containing: NSEvent.mouseLocation)
                self.showDock(on: screen)
            } else {
                self.refreshPanelContentsAndGeometry(slideDirection: delta == 0 ? 0 : (delta > 0 ? 1 : -1))
            }
        }
        menuBar.onAddItems = { [weak self] in
            guard let self else { return }
            self.presentAddItemsPanel(forDrawerIndex: self.store.activeDrawerIndex)
        }
        menuBar.onNewDrawer = { [weak self] in
            self?.presentNewDrawerDialog()
        }
        menuBar.onOpenSettings = { [weak self] in
            self?.openSettings()
        }
        menuBar.onQuit = {
            NSApp.terminate(nil)
        }
    }

    private func observeState() {
        store.$settings
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.refreshPanelContentsAndGeometry(slideDirection: 0)
                }
            }
            .store(in: &cancellables)

        store.$drawers
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.refreshPanelContentsAndGeometry(slideDirection: 0)
                }
            }
            .store(in: &cancellables)

        localizer.$currentCode
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.contentView.reloadData(animatedSlideDirection: 0)
                }
            }
            .store(in: &cancellables)

        let spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleActiveSpaceDidChange()
            }
        }
        workspaceObservers.append(spaceObserver)

        let screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleScreenParametersDidChange()
            }
        }
        appObservers.append(screenObserver)
    }

    private func resolvedActiveScreen() -> NSScreen {
        if let activeScreen, NSScreen.screens.contains(where: { $0 === activeScreen }) {
            return activeScreen
        }
        return NativeDockGeometry.screen(containing: NSEvent.mouseLocation)
    }

    private func handleActiveSpaceDidChange() {
        gestureEngine.resetGestureState()

        if isDockVisible {
            let screen = resolvedActiveScreen()
            activeScreen = screen
            let metrics = NativeDockGeometry.metrics(for: screen)
            let targetFrame = computeShownFrame(metrics: metrics)
            panel.setFrame(targetFrame, display: true)
            panel.alphaValue = 1.0
            panel.orderFrontRegardless()
            OverlaySpaceManager.shared.attach(panel)
            gestureEngine.notifyVisibilityChanged(visible: true, screen: screen)
        }

        if folderStack.isVisible {
            folderStack.reassertVisibilityAfterSpaceChange()
        }

        if isBackgroundAppPickerActive {
            backgroundAppPicker?.reassertVisibilityAfterSpaceChange()
        }
    }

    private func handleScreenParametersDidChange() {
        guard isDockVisible else { return }
        let screen = resolvedActiveScreen()
        activeScreen = screen
        let metrics = NativeDockGeometry.metrics(for: screen)
        let targetFrame = computeShownFrame(metrics: metrics)
        panel.setFrame(targetFrame, display: true)
        OverlaySpaceManager.shared.attach(panel)
    }

    // MARK: - Show / Hide / Drawer Switching

    public func showDock(on screen: NSScreen) {
        activeScreen = screen
        let metrics = NativeDockGeometry.metrics(for: screen)
        let targetFrame = computeShownFrame(metrics: metrics)

        if isDockVisible {
            panel.setFrame(targetFrame, display: true)
            panel.orderFrontRegardless()
            OverlaySpaceManager.shared.attach(panel)
            return
        }

        isDockVisible = true
        contentView.reloadData(animatedSlideDirection: 0)

        // Start tucked behind the native macOS Dock and slide smoothly upward into place.
        let hiddenStartY = max(metrics.screenFrame.minY, targetFrame.minY - min(metrics.dockFrame.height, 64))
        let startFrame = CGRect(
            x: targetFrame.minX,
            y: hiddenStartY,
            width: targetFrame.width,
            height: targetFrame.height
        )

        panel.setFrame(startFrame, display: false)
        panel.alphaValue = 0.0
        panel.orderFrontRegardless()
        OverlaySpaceManager.shared.attach(panel)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(targetFrame, display: true)
            panel.animator().alphaValue = 1.0
        }

        gestureEngine.notifyVisibilityChanged(visible: true, screen: screen)
    }

    public func hideDock() {
        guard isDockVisible else { return }
        folderStack.dismiss()
        isDockVisible = false
        contentView.clearHoverState()
        gestureEngine.notifyVisibilityChanged(visible: false)

        let screen = activeScreen ?? NativeDockGeometry.screen(containing: NSEvent.mouseLocation)
        let metrics = NativeDockGeometry.metrics(for: screen)
        let current = panel.frame
        let endY = max(metrics.screenFrame.minY, current.minY - min(metrics.dockFrame.height, 56))
        let endFrame = CGRect(x: current.minX, y: endY, width: current.width, height: current.height)

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.17
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(endFrame, display: true)
            panel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, !self.isDockVisible else { return }
                OverlaySpaceManager.shared.detach(self.panel)
                self.panel.orderOut(nil)
            }
        })
    }

    private func triggerGestureHaptic() {
        HapticFeedback.trigger(
            enabled: store.settings.hapticFeedbackEnabled,
            intensity: store.settings.hapticIntensity
        )
    }

    public func switchDrawer(by delta: Int) {
        guard store.switchDrawer(by: delta) else { return }
        folderStack.dismiss()
        refreshPanelContentsAndGeometry(slideDirection: delta > 0 ? 1 : -1)
    }

    /// Toggles Show Desktop:
    /// - If any regular app or Finder browser window is visible -> hides all apps and minimizes Finder windows,
    ///   saving a snapshot of what was hidden.
    /// - If Desktop is already clear and a snapshot exists -> opens a picker for the background apps.
    public func showDesktopByHidingApps() {
        let manageableApps = NSWorkspace.shared.runningApplications.filter(isManagedApplication)
        let finder = manageableApps.first { $0.bundleIdentifier == "com.apple.finder" }
        let visiblePIDs = WindowFitter.visibleApplicationPIDs()
        let visibleNonFinderApps = manageableApps.filter {
            $0.bundleIdentifier != "com.apple.finder" && !$0.isHidden && visiblePIDs.contains($0.processIdentifier)
        }
        let hasVisibleFinderWindows = WindowFitter.finderHasVisibleNormalWindows()
        let hasAnythingVisible = !visibleNonFinderApps.isEmpty || hasVisibleFinderWindows

        // Once the Desktop is clear, the next downward scroll should open the picker
        // whenever that option is enabled. Do not require a snapshot: macOS or another
        // app may already have hidden the running apps before DockDock captured them.
        if !hasAnythingVisible, store.settings.scrollDownToSelectBackgroundApp {
            presentBackgroundAppPicker()
            return
        }

        let decision = WindowFitter.decideDesktopToggleAction(
            hasVisibleAppsOrFinderWindows: hasAnythingVisible,
            hasSavedSnapshot: desktopRestoreSnapshot != nil
        )

        switch decision {
        case .showBackgroundAppPicker:
            guard store.settings.scrollDownToSelectBackgroundApp else { return }
            presentBackgroundAppPicker()

        case .hideAll:
            let previousSnapshot = desktopRestoreSnapshot
            let finderWasHiddenBeforeHide = previousSnapshot?.finderWasHiddenBeforeHide ?? (finder?.isHidden ?? false)
            let frontPID: pid_t?
            if let front = NSWorkspace.shared.frontmostApplication,
               front.bundleIdentifier != Bundle.main.bundleIdentifier {
                frontPID = previousSnapshot?.previousFrontmostPID ?? front.processIdentifier
            } else {
                frontPID = previousSnapshot?.previousFrontmostPID ?? runningApps.lastExternalFrontmostApp?.processIdentifier
            }
            let lastHiddenPID: pid_t?
            if let front = NSWorkspace.shared.frontmostApplication,
               front.bundleIdentifier != Bundle.main.bundleIdentifier {
                lastHiddenPID = front.processIdentifier
            } else {
                lastHiddenPID = runningApps.lastExternalFrontmostApp?.processIdentifier
                    ?? previousSnapshot?.lastHiddenAppPID
            }

            // Ensure Finder is briefly unhidden so macOS allows hiding the last visible third-party app.
            if let finder, finder.isHidden {
                finder.unhide()
            }

            var hiddenPIDs: [pid_t] = []
            var minimizedSystemSettingsWindows: [AXUIElement] = previousSnapshot?.minimizedSystemSettingsWindows ?? []
            for app in visibleNonFinderApps {
                if app.hide() {
                    hiddenPIDs.append(app.processIdentifier)
                } else if app.bundleIdentifier == "com.apple.systempreferences",
                          let minimized = WindowFitter.minimizeApplicationWindows(app, promptIfUntrusted: true),
                          !minimized.isEmpty {
                    hiddenPIDs.append(app.processIdentifier)
                    minimizedSystemSettingsWindows.append(contentsOf: minimized)
                }
            }

            let minimizedFinder = WindowFitter.minimizeFinderWindows(promptIfUntrusted: hasVisibleFinderWindows)
            var finderWasHiddenByDockDock = previousSnapshot?.finderWasHiddenByDockDock ?? false
            if minimizedFinder == nil, let finder {
                finderWasHiddenByDockDock = finder.hide() || finderWasHiddenByDockDock
            }

            let savedFinderWindows = (previousSnapshot?.minimizedFinderWindows ?? []) + (minimizedFinder ?? [])
            let allHiddenPIDs = Array(Set((previousSnapshot?.hiddenAppPIDs ?? []) + hiddenPIDs))
            if !allHiddenPIDs.isEmpty || !savedFinderWindows.isEmpty || !minimizedSystemSettingsWindows.isEmpty || finderWasHiddenByDockDock {
                desktopRestoreSnapshot = DesktopRestoreSnapshot(
                    hiddenAppPIDs: allHiddenPIDs,
                    lastHiddenAppPID: lastHiddenPID ?? previousSnapshot?.lastHiddenAppPID,
                    previousFrontmostPID: frontPID,
                    minimizedFinderWindows: savedFinderWindows,
                    minimizedSystemSettingsWindows: minimizedSystemSettingsWindows,
                    finderWasHiddenBeforeHide: finderWasHiddenBeforeHide,
                    finderWasHiddenByDockDock: finderWasHiddenByDockDock
                )
            }

        case .none:
            break
        }
    }

    private func isManagedApplication(_ app: NSRunningApplication) -> Bool {
        guard !app.isTerminated, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return false }
        return app.activationPolicy == .regular || app.bundleIdentifier == "com.apple.systempreferences"
    }

    private func presentBackgroundAppPicker() {
        let snapshot = desktopRestoreSnapshot
        let savedPIDs = Set(snapshot?.hiddenAppPIDs ?? [])
        let finderPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier
        let settingsPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first?.processIdentifier
        let includeFinder = !(snapshot?.minimizedFinderWindows.isEmpty ?? true) || (snapshot?.finderWasHiddenByDockDock ?? false)
        let includeSettings = !(snapshot?.minimizedSystemSettingsWindows.isEmpty ?? true)
        backgroundApps = NSWorkspace.shared.runningApplications
            .filter { app in
                isManagedApplication(app)
                    && (savedPIDs.contains(app.processIdentifier)
                        || app.isHidden
                        || (includeFinder && app.processIdentifier == finderPID)
                        || (includeSettings && app.processIdentifier == settingsPID))
            }
            .sorted {
                ($0.localizedName ?? $0.bundleIdentifier ?? "").localizedCaseInsensitiveCompare(
                    $1.localizedName ?? $1.bundleIdentifier ?? ""
                ) == .orderedAscending
            }
        guard !backgroundApps.isEmpty else { return }
        if let lastHiddenPID = snapshot?.lastHiddenAppPID,
           let lastHiddenIndex = backgroundApps.firstIndex(where: { $0.processIdentifier == lastHiddenPID }) {
            selectedBackgroundAppIndex = lastHiddenIndex
        } else {
            selectedBackgroundAppIndex = 0
        }
        if backgroundAppPicker == nil {
            let picker = BackgroundAppPickerPanel(localizer: localizer)
            picker.onSelectApplication = { [weak self] index in
                self?.selectBackgroundApp(at: index)
            }
            picker.onConfirmSelection = { [weak self] in
                self?.confirmSelectedBackgroundApp()
            }
            backgroundAppPicker = picker
        }
        let screen = NativeDockGeometry.screen(containing: NSEvent.mouseLocation)
        backgroundAppPicker?.show(
            application: backgroundApps[selectedBackgroundAppIndex],
            applications: backgroundApps,
            index: selectedBackgroundAppIndex,
            count: backgroundApps.count,
            style: store.settings.backgroundAppPickerStyle,
            on: screen,
            gap: CGFloat(store.settings.gapAboveNativeDock),
            clarity: CGFloat(store.settings.glassClarity)
        )
    }

    @discardableResult
    private func selectBackgroundApp(by delta: Int) -> Bool {
        guard isBackgroundAppPickerActive, !backgroundApps.isEmpty else { return false }
        selectBackgroundApp(at: (selectedBackgroundAppIndex + delta + backgroundApps.count) % backgroundApps.count)
        return true
    }

    private func selectBackgroundApp(at index: Int) {
        guard isBackgroundAppPickerActive, backgroundApps.indices.contains(index) else { return }
        selectedBackgroundAppIndex = index
        backgroundAppPicker?.update(
            application: backgroundApps[selectedBackgroundAppIndex],
            applications: backgroundApps,
            index: selectedBackgroundAppIndex,
            count: backgroundApps.count,
            style: store.settings.backgroundAppPickerStyle
        )
    }

    private func confirmSelectedBackgroundApp() {
        guard isBackgroundAppPickerActive,
              backgroundApps.indices.contains(selectedBackgroundAppIndex) else { return }
        let app = backgroundApps[selectedBackgroundAppIndex]
        if app.bundleIdentifier == "com.apple.finder", let snapshot = desktopRestoreSnapshot {
            WindowFitter.restoreMinimizedWindows(snapshot.minimizedFinderWindows)
            if snapshot.finderWasHiddenByDockDock {
                app.unhide()
            }
        } else if app.bundleIdentifier == "com.apple.systempreferences", let snapshot = desktopRestoreSnapshot {
            WindowFitter.restoreMinimizedWindows(snapshot.minimizedSystemSettingsWindows)
            app.unhide()
        } else {
            app.unhide()
        }
        app.activate(options: [.activateAllWindows])
        dismissBackgroundAppPicker()
    }

    private func dismissBackgroundAppPicker() {
        backgroundAppPicker?.dismissPicker()
        backgroundApps.removeAll()
        selectedBackgroundAppIndex = 0
    }

    /// Expands the active user window to fill the screen visible frame (like Fn+Ctrl+F),
    /// or toggles native Full Screen (Fn+F) when already filled if enabled, then hides DockDock.
    public func fillActiveWindow() {
        let handled = WindowFitter.fillOrToggleFullScreenFrontmostWindow(
            fallbackApp: runningApps.lastExternalFrontmostApp,
            allowFullscreenToggle: store.settings.scrollUpToggleFullscreenWhenFilled
        )
        if handled {
            hideDock()
        }
    }

    private func refreshPanelContentsAndGeometry(slideDirection: Int) {
        contentView.reloadData(animatedSlideDirection: slideDirection)
        guard isDockVisible else { return }
        let screen = activeScreen ?? NativeDockGeometry.screen(containing: NSEvent.mouseLocation)
        let metrics = NativeDockGeometry.metrics(for: screen)
        let targetFrame = computeShownFrame(metrics: metrics)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(targetFrame, display: true)
        }
    }

    private func computeShownFrame(metrics: NativeDockMetrics) -> CGRect {
        let maxW = max(320, metrics.screenFrame.width - 32)
        let screen = activeScreen ?? NativeDockGeometry.screen(containing: metrics.screenFrame.origin)
        let size = contentView.preferredPanelSize(maxWidth: maxW, screen: screen)
        let x = round(metrics.screenFrame.midX - size.width / 2)
        // Subtract pillBottomInset (12) so the glass pill rests at exact gap above native Dock.
        let y = round(metrics.dockTopY + CGFloat(store.settings.gapAboveNativeDock) - 12)
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    // MARK: - Settings & Dialogs

    public func openSettings() {
        if settingsController == nil {
            settingsController = SettingsWindowController(
                store: store,
                localizer: localizer,
                onAddItemsToDrawer: { [weak self] drawerIndex in
                    self?.presentAddItemsPanel(forDrawerIndex: drawerIndex)
                },
                onResetRequested: { [weak self] in
                    self?.presentResetConfirmation()
                }
            )
        }
        settingsController?.showWindowAndActivate()
    }

    private func presentAddItemsPanel(forDrawerIndex drawerIndex: Int) {
        isModalDialogOpen = true
        defer {
            isModalDialogOpen = false
            gestureEngine.evaluateCursorSafeZone()
        }

        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.treatsFilePackagesAsDirectories = false
        panel.prompt = localizer.tr("dialog.add_panel_prompt")
        panel.message = localizer.tr("dialog.add_panel_message")
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            store.addItems(from: panel.urls, toDrawerAt: drawerIndex)
            if drawerIndex == store.activeDrawerIndex {
                refreshPanelContentsAndGeometry(slideDirection: 0)
            }
        }
    }

    private func presentNewDrawerDialog() {
        isModalDialogOpen = true
        defer {
            isModalDialogOpen = false
            gestureEngine.evaluateCursorSafeZone()
        }

        let alert = NSAlert()
        alert.messageText = localizer.tr("dialog.new_drawer_title")
        alert.informativeText = localizer.tr("dialog.new_drawer_message")
        alert.addButton(withTitle: localizer.tr("dialog.create"))
        alert.addButton(withTitle: localizer.tr("dialog.cancel"))

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = localizer.tr("dialog.drawer_name_placeholder")
        alert.accessoryView = field

        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            store.addDrawer(name: field.stringValue)
            refreshPanelContentsAndGeometry(slideDirection: 1)
        }
    }

    private func presentRenameCurrentDrawerDialog() {
        isModalDialogOpen = true
        defer {
            isModalDialogOpen = false
            gestureEngine.evaluateCursorSafeZone()
        }

        let current = store.activeDrawer
        let alert = NSAlert()
        alert.messageText = localizer.tr("dialog.rename_drawer_title")
        alert.informativeText = localizer.tr("dialog.rename_drawer_message")
        alert.addButton(withTitle: localizer.tr("dialog.rename"))
        alert.addButton(withTitle: localizer.tr("dialog.cancel"))

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = current.name
        field.placeholderString = localizer.tr("dialog.drawer_name_placeholder")
        alert.accessoryView = field

        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            store.renameDrawer(id: current.id, to: field.stringValue)
            refreshPanelContentsAndGeometry(slideDirection: 0)
        }
    }

    private func presentDeleteCurrentDrawerDialog() {
        guard store.drawers.count > 1 else { return }
        isModalDialogOpen = true
        defer {
            isModalDialogOpen = false
            gestureEngine.evaluateCursorSafeZone()
        }

        let current = store.activeDrawer
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = localizer.tr("dialog.confirm_delete_drawer_title", current.name)
        alert.informativeText = localizer.tr("dialog.confirm_delete_drawer_message")
        alert.addButton(withTitle: localizer.tr("dialog.delete"))
        alert.addButton(withTitle: localizer.tr("dialog.cancel"))

        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            store.deleteDrawer(id: current.id)
            refreshPanelContentsAndGeometry(slideDirection: -1)
        }
    }

    private func presentResetConfirmation() {
        isModalDialogOpen = true
        defer {
            isModalDialogOpen = false
            gestureEngine.evaluateCursorSafeZone()
        }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = localizer.tr("dialog.reset_title")
        alert.informativeText = localizer.tr("dialog.reset_message")
        alert.addButton(withTitle: localizer.tr("dialog.reset_confirm"))
        alert.addButton(withTitle: localizer.tr("dialog.cancel"))

        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            store.resetToDefaults()
            refreshPanelContentsAndGeometry(slideDirection: 0)
        }
    }

    // MARK: - DockContentViewDelegate

    public func dockContentView(_ view: DockContentView, didClickItem item: DockItem, anchorRectInScreen: CGRect) {
        switch item.kind {
        case .application:
            folderStack.dismiss()
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: item.url, configuration: config) { _, _ in }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                self?.hideDock()
            }

        case .folder:
            if item.folderDisplayMode == .stackGrid {
                let screen = activeScreen ?? NativeDockGeometry.screen(containing: NSEvent.mouseLocation)
                folderStack.show(
                    folderURL: item.url,
                    anchoredAbove: anchorRectInScreen,
                    on: screen,
                    glassClarity: CGFloat(store.settings.glassClarity),
                    localizer: localizer,
                    onOpenEntry: { [weak self] url in
                        NSWorkspace.shared.open(url)
                        self?.hideDock()
                    },
                    onOpenInFinder: { [weak self] url in
                        NSWorkspace.shared.open(url)
                        self?.hideDock()
                    }
                )
            } else {
                NSWorkspace.shared.open(item.url)
                hideDock()
            }

        case .file:
            folderStack.dismiss()
            NSWorkspace.shared.open(item.url)
            hideDock()
        }
    }

    public func dockContentView(_ view: DockContentView, didDropExternalURLs urls: [URL], ontoApp item: DockItem) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open(urls, withApplicationAt: item.url, configuration: config) { _, _ in }
    }

    public func dockContentView(_ view: DockContentView, didDropExternalURLs urls: [URL], atIndex index: Int) {
        store.addItems(from: urls, toDrawerAt: store.activeDrawerIndex, insertAt: index)
        refreshPanelContentsAndGeometry(slideDirection: 0)
    }

    public func dockContentView(_ view: DockContentView, didReorderItemFrom sourceIndex: Int, to destinationIndex: Int) {
        store.moveItem(inDrawerAt: store.activeDrawerIndex, from: sourceIndex, to: destinationIndex)
        refreshPanelContentsAndGeometry(slideDirection: 0)
    }

    public func dockContentView(_ view: DockContentView, didDragRemoveItem item: DockItem) {
        store.removeItem(id: item.id)
        refreshPanelContentsAndGeometry(slideDirection: 0)
    }

    public func dockContentView(_ view: DockContentView, didRequestSelectDrawer index: Int) {
        let delta = index - store.activeDrawerIndex
        guard delta != 0 else { return }
        store.selectDrawer(at: index)
        folderStack.dismiss()
        refreshPanelContentsAndGeometry(slideDirection: delta > 0 ? 1 : -1)
    }

    public func dockContentView(_ view: DockContentView, didRequestSwitchDrawer delta: Int) {
        switchDrawer(by: delta)
    }

    public func dockContentView(_ view: DockContentView, didRequestAddItems: Void) {
        presentAddItemsPanel(forDrawerIndex: store.activeDrawerIndex)
    }

    public func dockContentView(_ view: DockContentView, didRequestAddSingleURL url: URL) {
        store.addItems(from: [url], toDrawerAt: store.activeDrawerIndex)
        refreshPanelContentsAndGeometry(slideDirection: 0)
    }

    public func dockContentView(_ view: DockContentView, didRequestNewDrawer: Void) {
        presentNewDrawerDialog()
    }

    public func dockContentView(_ view: DockContentView, didRequestRenameCurrentDrawer: Void) {
        presentRenameCurrentDrawerDialog()
    }

    public func dockContentView(_ view: DockContentView, didRequestDeleteCurrentDrawer: Void) {
        presentDeleteCurrentDrawerDialog()
    }

    public func dockContentView(_ view: DockContentView, didRequestSettings: Void) {
        openSettings()
    }

    public func dockContentView(_ view: DockContentView, didRequestRemoveItem item: DockItem) {
        store.removeItem(id: item.id)
        refreshPanelContentsAndGeometry(slideDirection: 0)
    }

    public func dockContentView(_ view: DockContentView, didRequestOpenInFinder item: DockItem) {
        NSWorkspace.shared.open(item.url)
        hideDock()
    }

    public func dockContentView(_ view: DockContentView, didRequestRevealInFinder item: DockItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
        hideDock()
    }

    public func dockContentView(_ view: DockContentView, didRequestOpenAsStack item: DockItem, anchorRectInScreen: CGRect) {
        let screen = activeScreen ?? NativeDockGeometry.screen(containing: NSEvent.mouseLocation)
        folderStack.show(
            folderURL: item.url,
            anchoredAbove: anchorRectInScreen,
            on: screen,
            glassClarity: CGFloat(store.settings.glassClarity),
            localizer: localizer,
            onOpenEntry: { [weak self] url in
                NSWorkspace.shared.open(url)
                self?.hideDock()
            },
            onOpenInFinder: { [weak self] url in
                NSWorkspace.shared.open(url)
                self?.hideDock()
            }
        )
    }

    public func dockContentView(_ view: DockContentView, didRequestSetFolderMode mode: FolderDisplayMode, for item: DockItem) {
        store.setFolderDisplayMode(mode, forItemID: item.id)
    }

    public func dockContentView(_ view: DockContentView, didRequestMoveItem item: DockItem, toDrawerIndex targetIndex: Int) {
        store.moveItem(id: item.id, fromDrawerAt: store.activeDrawerIndex, toDrawerAt: targetIndex)
        refreshPanelContentsAndGeometry(slideDirection: 0)
    }

    public func dockContentView(_ view: DockContentView, didRequestQuitApp item: DockItem) {
        runningApps.runningApplication(for: item.path)?.terminate()
    }

    public func dockContentView(_ view: DockContentView, didRequestHideApp item: DockItem) {
        runningApps.runningApplication(for: item.path)?.hide()
    }

    public func dockContentView(_ view: DockContentView, interactionStateChanged active: Bool) {
        if active {
            gestureEngine.cancelAutoHide()
        } else {
            gestureEngine.evaluateCursorSafeZone()
        }
    }
}
