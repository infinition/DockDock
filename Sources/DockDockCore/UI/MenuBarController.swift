import AppKit
import Foundation

@MainActor
public final class MenuBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let store: DockStore
    private let localizer: Localizer

    public var isDockVisibleProvider: () -> Bool = { false }
    public var onToggleDock: (() -> Void)?
    public var onSelectDrawer: ((Int) -> Void)?
    public var onAddItems: (() -> Void)?
    public var onNewDrawer: (() -> Void)?
    public var onOpenSettings: (() -> Void)?
    public var onQuit: (() -> Void)?

    public init(store: DockStore, localizer: Localizer = .shared) {
        self.store = store
        self.localizer = localizer
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        if let button = statusItem.button {
            button.image = Self.makeStatusIcon()
            button.image?.isTemplate = true
            button.toolTip = localizer.tr("app.name")
        }

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    public func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let visible = isDockVisibleProvider()
        let toggleTitle = visible ? localizer.tr("menu.hide_dock") : localizer.tr("menu.show_dock")
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(handleToggle), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let drawersItem = NSMenuItem(title: localizer.tr("menu.drawers"), action: nil, keyEquivalent: "")
        let drawersSubmenu = NSMenu()
        for (idx, drawer) in store.drawers.enumerated() {
            let item = NSMenuItem(title: drawer.name, action: #selector(handleSelectDrawer(_:)), keyEquivalent: "")
            item.target = self
            item.tag = idx
            item.state = idx == store.activeDrawerIndex ? .on : .off
            drawersSubmenu.addItem(item)
        }
        drawersItem.submenu = drawersSubmenu
        menu.addItem(drawersItem)

        menu.addItem(.separator())

        let addItem = NSMenuItem(title: localizer.tr("menu.add_items"), action: #selector(handleAddItems), keyEquivalent: "")
        addItem.target = self
        menu.addItem(addItem)

        let newDrawerItem = NSMenuItem(title: localizer.tr("menu.new_drawer"), action: #selector(handleNewDrawer), keyEquivalent: "")
        newDrawerItem.target = self
        menu.addItem(newDrawerItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: localizer.tr("menu.settings"), action: #selector(handleSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: localizer.tr("menu.quit"), action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func handleToggle() { onToggleDock?() }
    @objc private func handleSelectDrawer(_ sender: NSMenuItem) { onSelectDrawer?(sender.tag) }
    @objc private func handleAddItems() { onAddItems?() }
    @objc private func handleNewDrawer() { onNewDrawer?() }
    @objc private func handleSettings() { onOpenSettings?() }
    @objc private func handleQuit() { onQuit?() }

    private static func makeStatusIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            // Lower bar (representing native macOS Dock)
            let bottomBar = NSBezierPath(roundedRect: NSRect(x: 2.5, y: 2.5, width: 13, height: 4), xRadius: 1.8, yRadius: 1.8)
            bottomBar.lineWidth = 1.4
            bottomBar.stroke()

            // Upper stacked bar (representing DockDock drawer)
            let topBar = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 8.5, width: 15, height: 5.5), xRadius: 2.2, yRadius: 2.2)
            topBar.fill()

            // Subtle dots inside upper pill cut out with clear blend
            NSGraphicsContext.current?.cgContext.setBlendMode(.clear)
            let dotY: CGFloat = 10.25
            for dx in [4.5, 8.0, 11.5] as [CGFloat] {
                let dot = NSBezierPath(ovalIn: NSRect(x: dx, y: dotY, width: 2.0, height: 2.0))
                dot.fill()
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}
