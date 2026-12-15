import AppKit
import Foundation

@MainActor
public final class DockPanel: NSPanel {
    public init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        // Place immediately beneath the native macOS Dock so DockDock slides cleanly from behind it.
        let dockLevel = Int(CGWindowLevelForKey(.dockWindow))
        level = NSWindow.Level(rawValue: max(Int(CGWindowLevelForKey(.floatingWindow)), dockLevel - 1))
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = false
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }
}
