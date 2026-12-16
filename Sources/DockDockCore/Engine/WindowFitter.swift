import AppKit
import ApplicationServices
import Foundation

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

    /// Expands the active application's focused standard window (including Finder file browser windows)
    /// to fill the screen's visible frame (matching macOS Fn+Ctrl+F Fill without native Full Screen).
    @discardableResult
    public static func fillFrontmostWindow(fallbackApp: NSRunningApplication? = nil) -> Bool {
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
        guard let windowElement = bestResizableStandardWindow(of: appElement) else {
            return false
        }

        let targetScreen = screen(for: windowElement) ?? NativeDockGeometry.screen(containing: NSEvent.mouseLocation)
        let visible = targetScreen.visibleFrame
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? targetScreen.frame.maxY

        // Convert AppKit bottom-left visibleFrame into AX top-left coordinates.
        var targetPos = CGPoint(x: round(visible.minX), y: round(primaryMaxY - visible.maxY))
        var targetSize = CGSize(width: round(visible.width), height: round(visible.height))

        // Set position, then size, then position again so constrained windows align flush.
        if let posVal = AXValueCreate(.cgPoint, &targetPos) {
            AXUIElementSetAttributeValue(windowElement, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal = AXValueCreate(.cgSize, &targetSize) {
            AXUIElementSetAttributeValue(windowElement, kAXSizeAttribute as CFString, sizeVal)
        }
        if let posVal = AXValueCreate(.cgPoint, &targetPos) {
            AXUIElementSetAttributeValue(windowElement, kAXPositionAttribute as CFString, posVal)
        }

        return true
    }

    /// Minimizes all open standard browser windows belonging to Finder (skipping the Desktop surface).
    /// Returns true if Accessibility was available to inspect/minimize Finder windows.
    @discardableResult
    public static func minimizeFinderWindows(promptIfUntrusted: Bool = false) -> Bool {
        guard AXIsProcessTrusted() else {
            if promptIfUntrusted {
                requestAccessibilityPrompt()
            }
            return false
        }

        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else {
            return true
        }

        let appElement = AXUIElementCreateApplication(finder.processIdentifier)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else {
            return true
        }

        for window in windows {
            guard isStandardWindow(window), !isMinimized(window) else { continue }
            var minimizable: DarwinBoolean = false
            if AXUIElementIsAttributeSettable(window, kAXMinimizedAttribute as CFString, &minimizable) == .success,
               minimizable.boolValue {
                AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
            }
        }
        return true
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

    private static func bestResizableStandardWindow(of appElement: AXUIElement) -> AXUIElement? {
        var focusedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedRef) == .success,
           let ref = focusedRef {
            let win = ref as! AXUIElement
            if isResizableStandardWindow(win) {
                return win
            }
        }

        var mainRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &mainRef) == .success,
           let ref = mainRef {
            let win = ref as! AXUIElement
            if isResizableStandardWindow(win) {
                return win
            }
        }

        var windowsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
           let windows = windowsRef as? [AXUIElement] {
            if let match = windows.first(where: { isResizableStandardWindow($0) }) {
                return match
            }
            // Fallback for apps with custom non-standard document subroles that still expose settable size.
            if let fallback = windows.first(where: { isWindowWithSettableSize($0) }) {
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

    private static func isWindowWithSettableSize(_ element: AXUIElement) -> Bool {
        var roleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success,
              (roleRef as? String) == (kAXWindowRole as String),
              !isMinimized(element) else {
            return false
        }
        var sizeSettable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &sizeSettable) == .success
            && sizeSettable.boolValue
    }

    private static func isResizableStandardWindow(_ element: AXUIElement) -> Bool {
        isStandardWindow(element) && isWindowWithSettableSize(element)
    }

    private static func screen(for windowElement: AXUIElement) -> NSScreen? {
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
        let centerAppKit = CGPoint(
            x: axPos.x + axSize.width / 2,
            y: primaryMaxY - (axPos.y + axSize.height / 2)
        )
        return NSScreen.screens.first { $0.frame.contains(centerAppKit) }
    }
}
