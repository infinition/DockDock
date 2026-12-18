import AppKit
import Foundation

@MainActor
public final class ScrollGestureEngine {
    public var isDockVisibleProvider: () -> Bool = { false }
    public var customDockFrameProvider: () -> CGRect? = { nil }
    public var backgroundAppPickerFrameProvider: () -> CGRect? = { nil }
    public var activePopoverFrameProvider: () -> CGRect? = { nil }
    public var isInteractionActiveProvider: () -> Bool = { false }
    public var thresholdsProvider: () -> GestureThresholds = { GestureThresholds() }
    public var autoHideSettingsProvider: () -> (enabled: Bool, delay: Double) = { (true, 0.55) }

    public var onReveal: ((NSScreen) -> Void)?
    public var onHide: ((_ fromGesture: Bool) -> Void)?
    public var onGestureRecognized: ((GestureAction) -> Void)?
    public var onShowDesktop: (() -> Void)?
    public var onFillActiveWindow: (() -> Void)?
    public var onSwitchDrawer: ((Int) -> Void)?
    public var onSelectBackgroundApp: ((Int) -> Void)?
    public var onConfirmBackgroundApp: (() -> Void)?
    public var onCancelBackgroundApp: (() -> Void)?

    private let classifier = GestureClassifier()
    private var globalScrollMonitor: Any?
    private var localScrollMonitor: Any?
    private var localKeyMonitor: Any?

    // Active ONLY while DockDock is visible (zero idle overhead when hidden).
    private var visibleMouseMoveMonitor: Any?
    private var visibleGlobalClickMonitor: Any?
    private var visibleMouseUpMonitor: Any?
    private var hideWorkItem: DispatchWorkItem?
    private var lastShownScreen: NSScreen?

    public init() {}

    public func start() {
        stop()

        globalScrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            Task { @MainActor in
                self?.handleScrollEvent(event)
            }
        }

        localScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            if self.handleScrollEvent(event) {
                return nil
            }
            return event
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let pickerActive = self.thresholdsProvider().backgroundAppPickerActive
            guard self.isDockVisibleProvider() || pickerActive else { return event }
            if let firstResponder = event.window?.firstResponder, firstResponder is NSTextView {
                return event
            }
            switch event.keyCode {
            case 53: // Escape
                if pickerActive {
                    self.onCancelBackgroundApp?()
                } else {
                    self.onHide?(false)
                }
                return nil
            case 123: // Left arrow
                self.dispatch(pickerActive ? .selectBackgroundApp(delta: -1) : .switchDrawer(delta: -1))
                return nil
            case 124: // Right arrow
                self.dispatch(pickerActive ? .selectBackgroundApp(delta: 1) : .switchDrawer(delta: 1))
                return nil
            case 126 where pickerActive: // Up arrow
                self.dispatch(.confirmBackgroundApp)
                return nil
            case 125 where pickerActive: // Down arrow
                self.dispatch(.confirmBackgroundApp)
                return nil
            case 36 where pickerActive: // Return
                self.dispatch(.confirmBackgroundApp)
                return nil
            case 76 where pickerActive: // Keypad Enter
                self.dispatch(.confirmBackgroundApp)
                return nil
            default:
                return event
            }
        }
    }

    public func stop() {
        cancelAutoHide()
        deactivateVisibleMonitors()

        if let monitor = globalScrollMonitor {
            NSEvent.removeMonitor(monitor)
            globalScrollMonitor = nil
        }
        if let monitor = localScrollMonitor {
            NSEvent.removeMonitor(monitor)
            localScrollMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }

    public func notifyVisibilityChanged(visible: Bool, screen: NSScreen? = nil) {
        if visible {
            lastShownScreen = screen
            cancelAutoHide()
            activateVisibleMonitors()
        } else {
            lastShownScreen = nil
            cancelAutoHide()
            deactivateVisibleMonitors()
            classifier.clearAccumulatorsPreservingLocks()
        }
    }

    public func resetGestureState() {
        classifier.reset()
    }

    public func cancelAutoHide() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
    }

    public func evaluateCursorSafeZone() {
        guard isDockVisibleProvider() else {
            cancelAutoHide()
            return
        }
        let autoHide = autoHideSettingsProvider()
        guard autoHide.enabled else {
            cancelAutoHide()
            return
        }
        // Never auto-hide while a drag, context menu, dialog, or held mouse button is active.
        if isInteractionActiveProvider() || NSEvent.pressedMouseButtons != 0 {
            cancelAutoHide()
            return
        }

        let mouse = NSEvent.mouseLocation
        if isPointerInsideSafeZone(mouse) {
            cancelAutoHide()
        } else if hideWorkItem == nil {
            scheduleAutoHide(delay: autoHide.delay)
        }
    }

    private func activateVisibleMonitors() {
        guard visibleMouseMoveMonitor == nil else { return }

        visibleMouseMoveMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateCursorSafeZone()
            }
        }

        visibleMouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp, .rightMouseUp]) { [weak self] _ in
            Task { @MainActor in
                // Re-evaluate safe zone gently after a drag or click finishes.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    self?.evaluateCursorSafeZone()
                }
            }
        }

        visibleGlobalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let pickerActive = self.thresholdsProvider().backgroundAppPickerActive
                guard self.isDockVisibleProvider() || pickerActive else { return }
                if self.isInteractionActiveProvider() { return }
                let mouse = NSEvent.mouseLocation
                if pickerActive && !self.isPointerInsideNativeDock(mouse) {
                    self.onCancelBackgroundApp?()
                    return
                }
                // Do NOT hide on mouseDown inside DockDock, popover, or the native macOS Dock
                // (so dragging an icon from the official macOS Dock toward DockDock keeps DockDock open).
                if self.isPointerInsideCustomOrPopover(mouse) || self.isPointerInsideNativeDock(mouse) {
                    self.cancelAutoHide()
                    return
                }
                self.onHide?(false)
            }
        }
    }

    private func deactivateVisibleMonitors() {
        if let monitor = visibleMouseMoveMonitor {
            NSEvent.removeMonitor(monitor)
            visibleMouseMoveMonitor = nil
        }
        if let monitor = visibleGlobalClickMonitor {
            NSEvent.removeMonitor(monitor)
            visibleGlobalClickMonitor = nil
        }
        if let monitor = visibleMouseUpMonitor {
            NSEvent.removeMonitor(monitor)
            visibleMouseUpMonitor = nil
        }
    }

    private func scheduleAutoHide(delay: Double) {
        cancelAutoHide()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.isDockVisibleProvider() else { return }
                if self.isInteractionActiveProvider() || NSEvent.pressedMouseButtons != 0 { return }
                if !self.isPointerInsideSafeZone(NSEvent.mouseLocation) {
                    self.onHide?(false)
                }
            }
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    @discardableResult
    private func handleScrollEvent(_ event: NSEvent) -> Bool {
        let mouse = NSEvent.mouseLocation

        if let popoverFrame = activePopoverFrameProvider(), popoverFrame.contains(mouse) {
            return false
        }

        let screen = NativeDockGeometry.screen(containing: mouse)
        let metrics = NativeDockGeometry.metrics(for: screen)
        let thresholds = thresholdsProvider()
        let isOverPicker = thresholds.backgroundAppPickerActive
            && (backgroundAppPickerFrameProvider()?.contains(mouse) ?? false)
        let isOverNativeDock = metrics.scrollTriggerZone.contains(mouse) || isOverPicker
        let isDockVisible = isDockVisibleProvider()
        let isOverCustomDock = isDockVisible && (customDockFrameProvider()?.insetBy(dx: -16, dy: -16).contains(mouse) ?? false)

        guard isOverNativeDock || isOverCustomDock else {
            return false
        }

        var deltaX = Double(event.scrollingDeltaX)
        var deltaY = Double(event.scrollingDeltaY)
        if !event.hasPreciseScrollingDeltas,
           event.modifierFlags.contains(.shift),
           abs(deltaX) < 0.01,
           abs(deltaY) > 0.01 {
            deltaX = deltaY
            deltaY = 0
        }

        let sample = ScrollSample(
            deltaX: deltaX,
            deltaY: deltaY,
            isDirectionInverted: event.isDirectionInvertedFromDevice,
            hasPreciseDeltas: event.hasPreciseScrollingDeltas,
            isMomentum: !event.momentumPhase.isEmpty,
            isGestureEnded: event.phase == .ended || event.phase == .cancelled,
            timestamp: ProcessInfo.processInfo.systemUptime
        )

        guard let action = classifier.process(
            sample: sample,
            thresholds: thresholds,
            isDockVisible: isDockVisible,
            isOverNativeDock: isOverNativeDock,
            isOverCustomDock: isOverCustomDock
        ) else {
            return isOverCustomDock || (thresholds.backgroundAppPickerActive && isOverNativeDock)
        }

        dispatch(action, screen: screen)
        return true
    }

    private func dispatch(_ action: GestureAction, screen: NSScreen? = nil) {
        onGestureRecognized?(action)
        switch action {
        case .reveal:
            if let screen { onReveal?(screen) }
        case .hide:
            onHide?(true)
        case .showDesktop:
            onShowDesktop?()
        case .fillActiveWindow:
            onFillActiveWindow?()
        case .switchDrawer(let delta):
            onSwitchDrawer?(delta)
        case .selectBackgroundApp(let delta):
            onSelectBackgroundApp?(delta)
        case .confirmBackgroundApp:
            onConfirmBackgroundApp?()
        }
    }

    private func isPointerInsideNativeDock(_ point: CGPoint) -> Bool {
        let screen = resolvedScreen(containing: point)
        let metrics = NativeDockGeometry.metrics(for: screen)
        return metrics.scrollTriggerZone.contains(point)
    }

    private func isPointerInsideCustomOrPopover(_ point: CGPoint) -> Bool {
        if let customFrame = customDockFrameProvider(), customFrame.insetBy(dx: -8, dy: -8).contains(point) {
            return true
        }
        if let popoverFrame = activePopoverFrameProvider(), popoverFrame.insetBy(dx: -8, dy: -8).contains(point) {
            return true
        }
        return false
    }

    private func isPointerInsideSafeZone(_ point: CGPoint) -> Bool {
        if isPointerInsideCustomOrPopover(point) {
            return true
        }
        let screen = resolvedScreen(containing: point)
        let metrics = NativeDockGeometry.metrics(for: screen)
        if metrics.scrollTriggerZone.contains(point) {
            return true
        }
        if let customFrame = customDockFrameProvider() {
            let bridgeMinX = min(customFrame.minX, metrics.dockFrame.minX) - 28
            let bridgeMaxX = max(customFrame.maxX, metrics.dockFrame.maxX) + 28
            let bridgeRect = CGRect(
                x: bridgeMinX,
                y: metrics.screenFrame.minY,
                width: bridgeMaxX - bridgeMinX,
                height: customFrame.maxY - metrics.screenFrame.minY + 14
            )
            if bridgeRect.contains(point) {
                return true
            }
        }
        return false
    }

    private func resolvedScreen(containing point: CGPoint) -> NSScreen {
        if let lastShownScreen, NSScreen.screens.contains(where: { $0 === lastShownScreen }) {
            return lastShownScreen
        }
        return NativeDockGeometry.screen(containing: point)
    }
}
