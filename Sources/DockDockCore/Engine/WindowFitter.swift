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

    /// Expands the active application's focused window to fill the screen's visible frame
    /// (matching macOS Fn+Ctrl+F Fill behavior without entering native Full Screen).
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
        guard let windowElement = focusedOrMainWindow(of: appElement) else {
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

    private static func focusedOrMainWindow(of appElement: AXUIElement) -> AXUIElement? {
        var focusedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedRef) == .success,
           let ref = focusedRef {
            return (ref as! AXUIElement)
        }

        var mainRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &mainRef) == .success,
           let ref = mainRef {
            return (ref as! AXUIElement)
        }

        var windowsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
           let windows = windowsRef as? [AXUIElement],
           let first = windows.first {
            return first
        }

        return nil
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
