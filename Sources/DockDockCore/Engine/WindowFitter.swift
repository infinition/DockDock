import AppKit
import ApplicationServices
import Foundation

public enum WindowFillTransition: Sendable, Equatable {
    case fill
    case enterFullScreen
    case exitFullScreenToFill
}

public enum DesktopToggleAction: Sendable, Equatable {
    case hideAll
    case showBackgroundAppPicker
    case none
}

@MainActor
public enum WindowFitter {
    public static var isAccessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    public static func requestAccessibilityPrompt() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    public static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Pure state transition helper deciding whether to Fill (Fn+Ctrl+F), enter Full Screen (Fn+F),
    /// or exit Full Screen back to Fill.
    public nonisolated static func nextTransition(
        isFullScreen: Bool,
        isAlreadyFilled: Bool,
        allowFullscreenToggle: Bool
    ) -> WindowFillTransition {
        if allowFullscreenToggle {
            if isFullScreen {
                return .exitFullScreenToFill
            }
            if isAlreadyFilled {
                return .enterFullScreen
            }
        }
        return .fill
    }

    /// Pure decision helper for Show Desktop toggle:
    /// - If any app or Finder window is currently visible -> hide everything to reveal Desktop.
    /// - If Desktop is already clear and a previous snapshot exists -> open the background app picker.
    public nonisolated static func decideDesktopToggleAction(
        hasVisibleAppsOrFinderWindows: Bool,
        hasSavedSnapshot: Bool
    ) -> DesktopToggleAction {
        if hasVisibleAppsOrFinderWindows {
            return .hideAll
        }
        return hasSavedSnapshot ? .showBackgroundAppPicker : .none
    }

    /// Pure geometry check determining whether a window already fills the screen's visible frame
    /// (allowing tolerance for macOS tiling margins and character-grid apps like Terminal).
    public nonisolated static func isFrameFilled(
        windowFrame: CGRect,
        visibleFrame: CGRect,
        tolerance: CGFloat = 28
    ) -> Bool {
        abs(windowFrame.width - visibleFrame.width) <= tolerance
            && abs(windowFrame.height - visibleFrame.height) <= tolerance
            && abs(windowFrame.minX - visibleFrame.minX) <= tolerance
            && abs(windowFrame.minY - visibleFrame.minY) <= tolerance
    }

    /// Expands the active application's focused standard window (including Finder file browser windows):
    /// - Normal window -> Fill visible frame (like Fn+Ctrl+F).
    /// - Already filled window (when `allowFullscreenToggle` is true) -> Native Full Screen (like Fn+F).
    /// - Native Full Screen window (when `allowFullscreenToggle` is true) -> Exit Full Screen and return to Fill.
    @discardableResult
    public static func fillOrToggleFullScreenFrontmostWindow(
        fallbackApp: NSRunningApplication? = nil,
        allowFullscreenToggle: Bool = true
    ) -> Bool {
        guard AXIsProcessTrusted() else {
            requestAccessibilityPrompt()
            return false
        }

        let targetApp: NSRunningApplication?
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            targetApp = front
        } else {
            targetApp = fallbackApp
        }

        guard let app = targetApp else { return false }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        guard let windowElement = bestTargetStandardWindow(of: appElement) else {
            return false
        }

        let currentFrame = appKitFrame(of: windowElement)
        let targetScreen = screen(forAppKitFrame: currentFrame) ?? NativeDockGeometry.screen(containing: NSEvent.mouseLocation)
        let visible = targetScreen.visibleFrame

        let fullScreen = isFullScreen(windowElement)
        let alreadyFilled = currentFrame.map { isFrameFilled(windowFrame: $0, visibleFrame: visible) } ?? false

        let transition = nextTransition(
            isFullScreen: fullScreen,
            isAlreadyFilled: alreadyFilled,
            allowFullscreenToggle: allowFullscreenToggle
        )

        switch transition {
        case .fill:
            if fullScreen {
                // If toggle is disabled while in Full Screen, leave native Full Screen untouched.
                return false
            }
            applyFillFrame(windowElement, visibleFrame: visible, on: targetScreen)
            return true

        case .enterFullScreen:
            return setFullScreen(windowElement, enabled: true)

        case .exitFullScreenToFill:
            let exited = setFullScreen(windowElement, enabled: false)
            if exited {
                // After macOS finishes the native Full Screen Space exit animation, fit cleanly to visibleFrame.
                let pid = app.processIdentifier
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.80) {
                    Task { @MainActor in
                        let refreshedApp = AXUIElementCreateApplication(pid)
                        guard let refreshedWindow = bestTargetStandardWindow(of: refreshedApp) else { return }
                        let frameAfter = appKitFrame(of: refreshedWindow)
                        let scr = screen(forAppKitFrame: frameAfter) ?? targetScreen
                        applyFillFrame(refreshedWindow, visibleFrame: scr.visibleFrame, on: scr)
                    }
                }
            }
            return exited
        }
    }

    /// Minimizes all open standard browser windows belonging to Finder (skipping the Desktop surface).
    /// Returns the list of Finder windows minimized, or nil if Accessibility was not granted.
    @discardableResult
    public static func minimizeFinderWindows(promptIfUntrusted: Bool = false) -> [AXUIElement]? {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else {
            return []
        }
        return minimizeApplicationWindows(finder, promptIfUntrusted: promptIfUntrusted)
    }

    /// Minimizes standard windows for a running app, for apps that do not honor NSRunningApplication.hide().
    @discardableResult
    public static func minimizeApplicationWindows(
        _ app: NSRunningApplication,
        promptIfUntrusted: Bool = false
    ) -> [AXUIElement]? {
        guard AXIsProcessTrusted() else {
            if promptIfUntrusted {
                requestAccessibilityPrompt()
            }
            return nil
        }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else {
            return []
        }

        var minimized: [AXUIElement] = []
        for window in windows {
            guard isStandardWindow(window), !isMinimized(window) else { continue }
            var minimizable: DarwinBoolean = false
            if AXUIElementIsAttributeSettable(window, kAXMinimizedAttribute as CFString, &minimizable) == .success,
               minimizable.boolValue {
                if AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success {
                    minimized.append(window)
                }
            }
        }
        return minimized
    }

    /// Restores app windows previously minimized by DockDock.
    public static func restoreMinimizedWindows(_ windows: [AXUIElement]) {
        guard AXIsProcessTrusted(), !windows.isEmpty else { return }
        for window in windows {
            if isMinimized(window) {
                AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
        }
    }

    public static func visibleApplicationPIDs() -> Set<pid_t> {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return Set(list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int ?? -1) == 0,
                  (info[kCGWindowAlpha as String] as? Double ?? 0) > 0.01 else { return nil }
            return info[kCGWindowOwnerPID as String] as? pid_t
        })
    }

    /// Checks via Quartz window list (no Accessibility required) whether Finder currently has any normal window on screen.
    public static func finderHasVisibleNormalWindows() -> Bool {
        guard let finderPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier else {
            return false
        }
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for info in list {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid == finderPID else { continue }
            let layer = info[kCGWindowLayer as String] as? Int ?? -1
            let alpha = info[kCGWindowAlpha as String] as? Double ?? 0
            if layer == 0 && alpha > 0.01 {
                return true
            }
        }
        return false
    }

    private static func applyFillFrame(_ windowElement: AXUIElement, visibleFrame: CGRect, on screen: NSScreen) {
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        var targetPos = CGPoint(x: round(visibleFrame.minX), y: round(primaryMaxY - visibleFrame.maxY))
        var targetSize = CGSize(width: round(visibleFrame.width), height: round(visibleFrame.height))

        if let posVal = AXValueCreate(.cgPoint, &targetPos) {
            AXUIElementSetAttributeValue(windowElement, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal = AXValueCreate(.cgSize, &targetSize) {
            AXUIElementSetAttributeValue(windowElement, kAXSizeAttribute as CFString, sizeVal)
        }
        if let posVal = AXValueCreate(.cgPoint, &targetPos) {
            AXUIElementSetAttributeValue(windowElement, kAXPositionAttribute as CFString, posVal)
        }
    }

    private static func isFullScreen(_ element: AXUIElement) -> Bool {
        var fsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, "AXFullScreen" as CFString, &fsRef) == .success,
           let num = fsRef as? NSNumber {
            return num.boolValue
        }
        return false
    }

    @discardableResult
    private static func setFullScreen(_ element: AXUIElement, enabled: Bool) -> Bool {
        let value: CFBoolean = enabled ? kCFBooleanTrue : kCFBooleanFalse
        if AXUIElementSetAttributeValue(element, "AXFullScreen" as CFString, value) == .success {
            return true
        }
        // Fallback: press the window's native Full Screen button if direct AXFullScreen write is restricted.
        var btnRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXFullScreenButtonAttribute as CFString, &btnRef) == .success,
           let ref = btnRef {
            let btn = ref as! AXUIElement
            return AXUIElementPerformAction(btn, kAXPressAction as CFString) == .success
        }
        return false
    }

    private static func bestTargetStandardWindow(of appElement: AXUIElement) -> AXUIElement? {
        var focusedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedRef) == .success,
           let ref = focusedRef {
            let win = ref as! AXUIElement
            if isActionableStandardWindow(win) {
                return win
            }
        }

        var mainRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &mainRef) == .success,
           let ref = mainRef {
            let win = ref as! AXUIElement
            if isActionableStandardWindow(win) {
                return win
            }
        }

        var windowsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
           let windows = windowsRef as? [AXUIElement] {
            if let match = windows.first(where: { isActionableStandardWindow($0) }) {
                return match
            }
            if let fallback = windows.first(where: { isWindowWithSettableSizeOrFullScreen($0) }) {
                return fallback
            }
        }

        return nil
    }

    private static func isStandardWindow(_ element: AXUIElement) -> Bool {
        var roleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success,
              (roleRef as? String) == (kAXWindowRole as String) else {
            return false
        }

        var subroleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef) == .success,
           let subrole = subroleRef as? String {
            return subrole == (kAXStandardWindowSubrole as String)
        }
        return true
    }

    private static func isMinimized(_ element: AXUIElement) -> Bool {
        var minRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &minRef) == .success,
           let num = minRef as? NSNumber {
            return num.boolValue
        }
        return false
    }

    private static func isWindowWithSettableSizeOrFullScreen(_ element: AXUIElement) -> Bool {
        var roleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success,
              (roleRef as? String) == (kAXWindowRole as String),
              !isMinimized(element) else {
            return false
        }
        if isFullScreen(element) {
            return true
        }
        var sizeSettable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &sizeSettable) == .success
            && sizeSettable.boolValue
    }

    private static func isActionableStandardWindow(_ element: AXUIElement) -> Bool {
        isStandardWindow(element) && isWindowWithSettableSizeOrFullScreen(element)
    }

    private static func appKitFrame(of windowElement: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(windowElement, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(windowElement, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef,
              let sizeVal = sizeRef else {
            return nil
        }

        var axPos = CGPoint.zero
        var axSize = CGSize.zero
        guard CFGetTypeID(posVal) == AXValueGetTypeID(),
              CFGetTypeID(sizeVal) == AXValueGetTypeID(),
              AXValueGetValue(posVal as! AXValue, .cgPoint, &axPos),
              AXValueGetValue(sizeVal as! AXValue, .cgSize, &axSize) else {
            return nil
        }

        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? (NSScreen.main?.frame.maxY ?? 0)
        return CGRect(
            x: axPos.x,
            y: primaryMaxY - axPos.y - axSize.height,
            width: axSize.width,
            height: axSize.height
        )
    }

    private static func screen(forAppKitFrame frame: CGRect?) -> NSScreen? {
        guard let frame else { return nil }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        return NSScreen.screens.first { $0.frame.contains(center) }
    }
}
