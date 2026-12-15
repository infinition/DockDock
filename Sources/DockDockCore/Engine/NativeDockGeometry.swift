import AppKit
import ApplicationServices
import Foundation

public struct NativeDockMetrics: Sendable, Equatable {
    public let screenFrame: CGRect
    public let dockFrame: CGRect
    public let isAutoHidden: Bool

    public init(screenFrame: CGRect, dockFrame: CGRect, isAutoHidden: Bool) {
        self.screenFrame = screenFrame
        self.dockFrame = dockFrame
        self.isAutoHidden = isAutoHidden
    }

    /// Top Y coordinate (in AppKit screen coordinates) where the native Dock ends.
    public var dockTopY: CGFloat {
        dockFrame.maxY
    }

    /// Trigger zone covering the native Dock area so upward scrolls reveal DockDock.
    public var scrollTriggerZone: CGRect {
        let minHeight: CGFloat = isAutoHidden ? 48 : max(dockFrame.height, 48)
        let extraTopPadding: CGFloat = 14
        return CGRect(
            x: dockFrame.minX - 24,
            y: screenFrame.minY,
            width: dockFrame.width + 48,
            height: minHeight + extraTopPadding
        )
    }
}

@MainActor
public enum NativeDockGeometry {
    public static func screen(containing point: CGPoint) -> NSScreen {
        for screen in NSScreen.screens where screen.frame.contains(point) {
            return screen
        }
        return NSScreen.main ?? NSScreen.screens.first!
    }

    /// Returns the actual rendered icon size of the user's native macOS Dock on the given screen.
    public static func renderedIconSize(for screen: NSScreen? = nil) -> CGFloat {
        let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first
        let dockDefaults = UserDefaults(suiteName: "com.apple.dock")
        let configuredTile = CGFloat(dockDefaults?.double(forKey: "tilesize") ?? 0)

        if let s = targetScreen {
            let bottomInset = s.visibleFrame.minY - s.frame.minY
            if bottomInset >= 32 {
                // macOS Dock pill has ~4pt bottom margin and ~18pt combined vertical chrome/padding.
                let rendered = round(bottomInset - 22)
                let bounded = configuredTile > 0 ? min(configuredTile, rendered) : rendered
                return min(max(bounded, 32), 72)
            }
        }

        if configuredTile >= 32 {
            return min(max(round(configuredTile), 32), 68)
        }
        return 52
    }

    /// Reads persistent apps and folders currently pinned in the native macOS Dock (no permissions required).
    public static func nativeDockPersistentURLs() -> [URL] {
        guard let dockDefaults = UserDefaults(suiteName: "com.apple.dock") else { return [] }
        var urls: [URL] = []
        var seen = Set<String>()

        let sections = ["persistent-apps", "persistent-others"]
        for key in sections {
            guard let entries = dockDefaults.array(forKey: key) as? [[String: Any]] else { continue }
            for entry in entries {
                guard let tileData = entry["tile-data"] as? [String: Any],
                      let fileData = tileData["file-data"] as? [String: Any],
                      let urlString = fileData["_CFURLString"] as? String,
                      let url = URL(string: urlString)?.standardizedFileURL else {
                    continue
                }
                let path = url.path
                if FileManager.default.fileExists(atPath: path), !seen.contains(path) {
                    seen.insert(path)
                    urls.append(url)
                }
            }
        }
        return urls
    }

    public static func metrics(for screen: NSScreen) -> NativeDockMetrics {
        let frame = screen.frame
        let visible = screen.visibleFrame
        let bottomInset = visible.minY - frame.minY

        // Optional exact Dock frame via Accessibility if already trusted (never prompts).
        if AXIsProcessTrusted(), let axFrame = queryAccessibilityDockFrame(for: screen) {
            let isHidden = bottomInset < 4 && axFrame.height < 12
            let effectiveFrame = isHidden
                ? CGRect(x: frame.minX + frame.width * 0.15, y: frame.minY, width: frame.width * 0.70, height: 64)
                : axFrame
            return NativeDockMetrics(screenFrame: frame, dockFrame: effectiveFrame, isAutoHidden: bottomInset < 4)
        }

        // Zero-permission fallback using NSScreen.visibleFrame (exact height for always-visible bottom Dock).
        if bottomInset >= 4 {
            let estimatedWidth = min(frame.width * 0.88, max(frame.width * 0.60, 560))
            let dockRect = CGRect(
                x: frame.midX - estimatedWidth / 2,
                y: frame.minY,
                width: estimatedWidth,
                height: bottomInset
            )
            return NativeDockMetrics(screenFrame: frame, dockFrame: dockRect, isAutoHidden: false)
        }

        // Auto-hidden fallback when native Dock is hidden at bottom.
        let fallbackWidth = min(frame.width * 0.75, 700)
        let dockRect = CGRect(
            x: frame.midX - fallbackWidth / 2,
            y: frame.minY,
            width: fallbackWidth,
            height: 68
        )
        return NativeDockMetrics(screenFrame: frame, dockFrame: dockRect, isAutoHidden: true)
    }

    private static func queryAccessibilityDockFrame(for screen: NSScreen) -> CGRect? {
        guard let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return nil
        }
        let appElement = AXUIElementCreateApplication(dockApp.processIdentifier)
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return nil
        }

        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY

        for child in children {
            var roleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &roleRef)
            guard (roleRef as? String) == (kAXListRole as String) else { continue }

            var posRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &posRef) == .success,
                  AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &sizeRef) == .success,
                  let posVal = posRef,
                  let sizeVal = sizeRef else {
                continue
            }

            var axPos = CGPoint.zero
            var axSize = CGSize.zero
            if CFGetTypeID(posVal) == AXValueGetTypeID(),
               CFGetTypeID(sizeVal) == AXValueGetTypeID(),
               AXValueGetValue(posVal as! AXValue, .cgPoint, &axPos),
               AXValueGetValue(sizeVal as! AXValue, .cgSize, &axSize),
               axSize.width > 40, axSize.height > 10 {
                let appKitY = primaryMaxY - axPos.y - axSize.height
                let rect = CGRect(x: axPos.x, y: appKitY, width: axSize.width, height: axSize.height)
                if screen.frame.intersects(rect) {
                    return rect
                }
            }
        }

        return nil
    }
}
