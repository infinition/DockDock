import AppKit
import Foundation
import QuartzCore

@MainActor
public protocol DockContentViewDelegate: AnyObject {
    func dockContentView(_ view: DockContentView, didClickItem item: DockItem, anchorRectInScreen: CGRect)
    func dockContentView(_ view: DockContentView, didDropExternalURLs urls: [URL], ontoApp item: DockItem)
    func dockContentView(_ view: DockContentView, didDropExternalURLs urls: [URL], atIndex index: Int)
    func dockContentView(_ view: DockContentView, didReorderItemFrom sourceIndex: Int, to destinationIndex: Int)
    func dockContentView(_ view: DockContentView, didDragRemoveItem item: DockItem)
    func dockContentView(_ view: DockContentView, didRequestSelectDrawer index: Int)
    func dockContentView(_ view: DockContentView, didRequestSwitchDrawer delta: Int)
    func dockContentView(_ view: DockContentView, didRequestAddItems: Void)
    func dockContentView(_ view: DockContentView, didRequestNewDrawer: Void)
    func dockContentView(_ view: DockContentView, didRequestRenameCurrentDrawer: Void)
    func dockContentView(_ view: DockContentView, didRequestDeleteCurrentDrawer: Void)
    func dockContentView(_ view: DockContentView, didRequestSettings: Void)
    func dockContentView(_ view: DockContentView, didRequestRemoveItem item: DockItem)
    func dockContentView(_ view: DockContentView, didRequestOpenInFinder item: DockItem)
    func dockContentView(_ view: DockContentView, didRequestRevealInFinder item: DockItem)
    func dockContentView(_ view: DockContentView, didRequestOpenAsStack item: DockItem, anchorRectInScreen: CGRect)
    func dockContentView(_ view: DockContentView, didRequestSetFolderMode mode: FolderDisplayMode, for item: DockItem)
    func dockContentView(_ view: DockContentView, didRequestMoveItem item: DockItem, toDrawerIndex targetIndex: Int)
    func dockContentView(_ view: DockContentView, didRequestQuitApp item: DockItem)
    func dockContentView(_ view: DockContentView, didRequestHideApp item: DockItem)
    func dockContentView(_ view: DockContentView, interactionStateChanged active: Bool)
}

@MainActor
public final class DockContentView: NSView, NSDraggingSource {
    private static let internalDragType = NSPasteboard.PasteboardType("com.infinition.DockDock.itemIndex")

    public weak var delegate: DockContentViewDelegate?

    private var store: DockStore
    private let localizer: Localizer
    private let runningApps: RunningAppsMonitor

    // Visual layers & subviews
    private let shadowContainer = NSView()
    private let glassPill = NSVisualEffectView()
    private let glassRimLayer = CALayer()
    private let itemsHostView = NSView()
    private let insertionIndicator = NSView()
    private let emptyHintLabel = NSTextField(labelWithString: "")
    private let emptyAddButton = NSButton()

    // Tooltip pill
    private let tooltipContainer = NSVisualEffectView()
    private let tooltipLabel = NSTextField(labelWithString: "")

    // Drawer header pill (title + page dots + navigation)
    private let drawerBarContainer = NSVisualEffectView()
    private let drawerPrevButton = NSButton()
    private let drawerTitleLabel = NSTextField(labelWithString: "")
    private let drawerDotsStack = NSStackView()
    private let drawerNextButton = NSButton()
    private let drawerAddButton = NSButton()

    private var itemViews: [DockItemTileView] = []
    private var currentLayout = DockRowLayout(items: [], totalContentWidth: 0, maxItemHeight: 50)
    private var hoverX: CGFloat?
    private var hoveredIndex: Int?
    private var dropHighlightAppIndex: Int?
    private var dropInsertionIndex: Int?

    private var mouseDownPoint: CGPoint?
    private var mouseDownItemIndex: Int?
    private var draggingSourceIndex: Int?
    private var isContextMenuOpen = false
    private var isDragInProgress = false
    private var drawerBannerForceVisibleUntil: TimeInterval = 0
    private var trackingArea: NSTrackingArea?

    // Geometry constants
    private let pillBottomInset: CGFloat = 12
    private let pillHorizontalPadding: CGFloat = 14
    private let pillVerticalPadding: CGFloat = 10
    private let iconSpacing: CGFloat = 10
    private let drawerBarHeight: CGFloat = 24
    private let drawerBarGap: CGFloat = 8

    public var glassPillFrameInWindow: CGRect {
        glassPill.frame
    }

    public var isInteractionActive: Bool {
        isContextMenuOpen || isDragInProgress
    }

    public init(store: DockStore, localizer: Localizer = .shared, runningApps: RunningAppsMonitor) {
        self.store = store
        self.localizer = localizer
        self.runningApps = runningApps
        super.init(frame: NSRect(x: 0, y: 0, width: 520, height: 150))
        wantsLayer = true
        layer?.masksToBounds = false
        setupViews()
        registerForDraggedTypes([.fileURL, Self.internalDragType])
        reloadData(animatedSlideDirection: 0)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        // Soft ambient shadow behind glass pill
        shadowContainer.wantsLayer = true
        shadowContainer.layer?.masksToBounds = false
        shadowContainer.layer?.shadowColor = NSColor.black.cgColor
        shadowContainer.layer?.shadowOpacity = 0.34
        shadowContainer.layer?.shadowRadius = 18
        shadowContainer.layer?.shadowOffset = CGSize(width: 0, height: -5)
        addSubview(shadowContainer)

        // Frosted glass dock pill
        glassPill.material = .popover
        glassPill.blendingMode = .behindWindow
        glassPill.state = .active
        glassPill.wantsLayer = true
        glassPill.layer?.cornerRadius = 20
        glassPill.layer?.masksToBounds = true
        shadowContainer.addSubview(glassPill)

        glassRimLayer.cornerRadius = 20
        glassRimLayer.borderWidth = 1.0
        glassRimLayer.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor
        glassPill.layer?.addSublayer(glassRimLayer)

        // Items host (allows icons to extend above glass pill during magnification)
        itemsHostView.wantsLayer = true
        itemsHostView.layer?.masksToBounds = false
        addSubview(itemsHostView)

        // Insertion indicator during drag & drop
        insertionIndicator.wantsLayer = true
        insertionIndicator.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        insertionIndicator.layer?.cornerRadius = 1.5
        insertionIndicator.isHidden = true
        itemsHostView.addSubview(insertionIndicator)

        // Empty drawer state
        emptyHintLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        emptyHintLabel.textColor = .secondaryLabelColor
        emptyHintLabel.alignment = .center
        emptyHintLabel.isHidden = true
        addSubview(emptyHintLabel)

        emptyAddButton.bezelStyle = .rounded
        emptyAddButton.isBordered = false
        emptyAddButton.image = NSImage(systemSymbolName: "plus.circle.fill", accessibilityDescription: nil)
        emptyAddButton.contentTintColor = .secondaryLabelColor
        emptyAddButton.target = self
        emptyAddButton.action = #selector(handleAddButtonClicked)
        emptyAddButton.isHidden = true
        addSubview(emptyAddButton)

        // Drawer header bar capsule
        drawerBarContainer.material = .popover
        drawerBarContainer.blendingMode = .behindWindow
        drawerBarContainer.state = .active
        drawerBarContainer.wantsLayer = true
        drawerBarContainer.layer?.cornerRadius = 12
        drawerBarContainer.layer?.masksToBounds = true
        drawerBarContainer.layer?.borderWidth = 0.75
        drawerBarContainer.layer?.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor
        addSubview(drawerBarContainer)

        configureBarIconButton(drawerPrevButton, symbol: "chevron.left", action: #selector(handlePrevDrawerClicked))
        configureBarIconButton(drawerNextButton, symbol: "chevron.right", action: #selector(handleNextDrawerClicked))
        configureBarIconButton(drawerAddButton, symbol: "plus", action: #selector(handleAddButtonClicked))

        drawerTitleLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        drawerTitleLabel.textColor = .labelColor
        drawerTitleLabel.lineBreakMode = .byTruncatingTail

        drawerDotsStack.orientation = .horizontal
        drawerDotsStack.spacing = 5
        drawerDotsStack.alignment = .centerY

        drawerBarContainer.addSubview(drawerPrevButton)
        drawerBarContainer.addSubview(drawerTitleLabel)
        drawerBarContainer.addSubview(drawerDotsStack)
        drawerBarContainer.addSubview(drawerNextButton)
        drawerBarContainer.addSubview(drawerAddButton)

        // Floating tooltip pill
        tooltipContainer.material = .hudWindow
        tooltipContainer.blendingMode = .behindWindow
        tooltipContainer.state = .active
        tooltipContainer.wantsLayer = true
        tooltipContainer.layer?.cornerRadius = 7
        tooltipContainer.layer?.masksToBounds = true
        tooltipContainer.layer?.borderWidth = 0.75
        tooltipContainer.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        tooltipContainer.alphaValue = 0
        tooltipContainer.isHidden = true
        addSubview(tooltipContainer)

        tooltipLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        tooltipLabel.textColor = .labelColor
        tooltipLabel.alignment = .center
        tooltipContainer.addSubview(tooltipLabel)
    }

    private func configureBarIconButton(_ button: NSButton, symbol: String, action: Selector) {
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold))
        button.contentTintColor = .secondaryLabelColor
        button.target = self
        button.action = action
    }

    public func preferredPanelSize(maxWidth: CGFloat) -> CGSize {
        let base = CGFloat(store.settings.iconSize)
        let maxScale = store.settings.magnificationEnabled ? CGFloat(store.settings.magnificationScale) : 1.0
        let itemCount = store.activeDrawer.items.count

        let restingIconsWidth: CGFloat
        if itemCount == 0 {
            restingIconsWidth = 220
        } else {
            let magnifiedExtra = store.settings.magnificationEnabled ? base * (maxScale - 1.0) * 2.2 : 0
            restingIconsWidth = CGFloat(itemCount) * base + CGFloat(max(0, itemCount - 1)) * iconSpacing + magnifiedExtra
        }

        let desiredWidth = max(280, restingIconsWidth + pillHorizontalPadding * 2 + 64)
        let clampedWidth = min(maxWidth, desiredWidth)

        // Vertical budget: bottom margin + pill padding + max magnified icon + tooltip + drawer bar headroom.
        let maxIconH = base * maxScale
        let desiredHeight = pillBottomInset + pillVerticalPadding * 2 + maxIconH + 54
        return CGSize(width: ceil(clampedWidth), height: ceil(desiredHeight))
    }

    public func reloadData(animatedSlideDirection direction: Int = 0) {
        let drawer = store.activeDrawer

        if direction != 0 {
            animateHorizontalSlide(direction: direction)
            drawerBannerForceVisibleUntil = ProcessInfo.processInfo.systemUptime + 1.15
        }

        for tile in itemViews {
            tile.removeFromSuperview()
        }
        itemViews.removeAll()

        for item in drawer.items {
            let tile = DockItemTileView(
                item: item,
                icon: IconCache.shared.icon(forPath: item.path),
                isRunning: store.settings.showRunningIndicators && item.kind == .application && runningApps.isRunning(path: item.path)
            )
            itemsHostView.addSubview(tile)
            itemViews.append(tile)
        }

        emptyHintLabel.stringValue = localizer.tr("drawer.empty_hint")
        emptyAddButton.toolTip = localizer.tr("drawer.add_button_tooltip")
        drawerPrevButton.toolTip = localizer.tr("drawer.previous_tooltip")
        drawerNextButton.toolTip = localizer.tr("drawer.next_tooltip")
        drawerAddButton.toolTip = localizer.tr("drawer.add_button_tooltip")

        rebuildDrawerBar()
        updateLayout(animated: false)
    }

    public func refreshRunningIndicators() {
        let showDots = store.settings.showRunningIndicators
        for tile in itemViews {
            let running = showDots && tile.item.kind == .application && runningApps.isRunning(path: tile.item.path)
            tile.setRunning(running)
        }
    }

    public func clearHoverState() {
        hoverX = nil
        hoveredIndex = nil
        dropHighlightAppIndex = nil
        dropInsertionIndex = nil
        insertionIndicator.isHidden = true
        updateLayout(animated: true)
    }

    private func animateHorizontalSlide(direction: Int) {
        let transition = CATransition()
        transition.type = .push
        transition.subtype = direction > 0 ? .fromRight : .fromLeft
        transition.duration = 0.22
        transition.timingFunction = CAMediaTimingFunction(name: .easeOut)
        itemsHostView.layer?.add(transition, forKey: "drawerSlide")
    }

    private func rebuildDrawerBar() {
        let drawer = store.activeDrawer
        let total = store.drawers.count
        let activeIdx = store.activeDrawerIndex

        drawerBarContainer.isHidden = !store.settings.showDrawerBar
        drawerTitleLabel.stringValue = drawer.name
        drawerTitleLabel.sizeToFit()

        drawerPrevButton.isEnabled = activeIdx > 0
        drawerPrevButton.alphaValue = activeIdx > 0 ? 1.0 : 0.35
        drawerNextButton.isEnabled = activeIdx < total - 1
        drawerNextButton.alphaValue = activeIdx < total - 1 ? 1.0 : 0.35

        for arranged in drawerDotsStack.arrangedSubviews {
            drawerDotsStack.removeArrangedSubview(arranged)
            arranged.removeFromSuperview()
        }

        if total > 1 {
            for idx in 0..<total {
                let dot = DrawerDotButton(index: idx, isActive: idx == activeIdx)
                dot.target = self
                dot.action = #selector(handleDotClicked(_:))
                dot.toolTip = store.drawers[idx].name
                drawerDotsStack.addArrangedSubview(dot)
            }
        }
        drawerDotsStack.isHidden = total <= 1
    }

    public override func layout() {
        super.layout()
        updateLayout(animated: false)
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    public func updateLayout(animated: Bool) {
        let baseSize = CGFloat(store.settings.iconSize)
        let maxScale = CGFloat(store.settings.magnificationScale)
        let magEnabled = store.settings.magnificationEnabled
        let centerX = bounds.midX

        // Clamp effective base size if drawer has many items relative to panel width.
        let count = itemViews.count
        let maxAvailableIconsWidth = max(120, bounds.width - pillHorizontalPadding * 2 - 40)
        var effectiveBaseSize = baseSize
        if count > 0 {
            let needed = CGFloat(count) * baseSize + CGFloat(max(0, count - 1)) * iconSpacing
            if needed > maxAvailableIconsWidth {
                effectiveBaseSize = max(28, (maxAvailableIconsWidth - CGFloat(max(0, count - 1)) * iconSpacing) / CGFloat(count))
            }
        }

        currentLayout = MagnificationMath.computeRowLayout(
            itemCount: count,
            baseSize: effectiveBaseSize,
            spacing: iconSpacing,
            maxScale: maxScale,
            magnificationEnabled: magEnabled,
            hoverX: hoverX,
            containerCenterX: centerX
        )

        let isEmpty = count == 0
        let contentWidth = isEmpty ? 228 : currentLayout.totalContentWidth
        let pillWidth = min(bounds.width - 16, max(120, contentWidth + pillHorizontalPadding * 2))
        let pillHeight = effectiveBaseSize + pillVerticalPadding * 2
        let pillFrame = CGRect(
            x: round(centerX - pillWidth / 2),
            y: pillBottomInset,
            width: round(pillWidth),
            height: round(pillHeight)
        )

        let applyGeometry = {
            self.shadowContainer.frame = pillFrame
            self.glassPill.frame = self.shadowContainer.bounds
            self.glassRimLayer.frame = self.glassPill.bounds
            let radius = min(22, pillHeight * 0.28)
            self.glassPill.layer?.cornerRadius = radius
            self.glassRimLayer.cornerRadius = radius
            self.shadowContainer.layer?.shadowPath = CGPath(
                roundedRect: self.shadowContainer.bounds,
                cornerWidth: radius,
                cornerHeight: radius,
                transform: nil
            )

            self.itemsHostView.frame = self.bounds

            let iconBaselineY = pillFrame.minY + self.pillVerticalPadding
            for (idx, tile) in self.itemViews.enumerated() where idx < self.currentLayout.items.count {
                let layout = self.currentLayout.items[idx]
                let frame = CGRect(
                    x: layout.centerX - layout.size / 2,
                    y: iconBaselineY - 6,
                    width: layout.size,
                    height: layout.size + 6
                )
                tile.frame = frame
                tile.setDropHighlighted(self.dropHighlightAppIndex == idx)
            }

            self.emptyHintLabel.isHidden = !isEmpty
            self.emptyAddButton.isHidden = !isEmpty
            if isEmpty {
                self.emptyHintLabel.sizeToFit()
                let addSize: CGFloat = 20
                let totalW = self.emptyHintLabel.frame.width + addSize + 8
                let startX = pillFrame.midX - totalW / 2
                self.emptyHintLabel.frame = CGRect(
                    x: startX,
                    y: pillFrame.midY - self.emptyHintLabel.frame.height / 2,
                    width: self.emptyHintLabel.frame.width,
                    height: self.emptyHintLabel.frame.height
                )
                self.emptyAddButton.frame = CGRect(
                    x: self.emptyHintLabel.frame.maxX + 6,
                    y: pillFrame.midY - addSize / 2,
                    width: addSize,
                    height: addSize
                )
            }

            self.layoutInsertionIndicator(pillFrame: pillFrame)
            self.layoutDrawerBar(pillFrame: pillFrame)
            self.layoutTooltip(pillFrame: pillFrame)
        }

        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.10
                ctx.allowsImplicitAnimation = true
                applyGeometry()
            }
        } else {
            applyGeometry()
        }
    }

    private func layoutInsertionIndicator(pillFrame: CGRect) {
        guard let insertIdx = dropInsertionIndex, !itemViews.isEmpty else {
            insertionIndicator.isHidden = true
            return
        }
        let indicatorX: CGFloat
        if insertIdx <= 0, let first = currentLayout.items.first {
            indicatorX = first.centerX - first.size / 2 - iconSpacing / 2
        } else if insertIdx >= currentLayout.items.count, let last = currentLayout.items.last {
            indicatorX = last.centerX + last.size / 2 + iconSpacing / 2
        } else {
            let prev = currentLayout.items[insertIdx - 1]
            let next = currentLayout.items[insertIdx]
            indicatorX = (prev.centerX + prev.size / 2 + next.centerX - next.size / 2) / 2
        }
        insertionIndicator.frame = CGRect(
            x: round(indicatorX - 1.5),
            y: pillFrame.minY + 10,
            width: 3,
            height: pillFrame.height - 20
        )
        insertionIndicator.isHidden = false
    }

    private func layoutDrawerBar(pillFrame: CGRect) {
        guard store.settings.showDrawerBar else {
            drawerBarContainer.isHidden = true
            return
        }
        drawerBarContainer.isHidden = false

        let btnSize: CGFloat = 18
        let titleW = min(140, ceil(drawerTitleLabel.frame.width))
        let dotsCount = store.drawers.count
        let dotsW: CGFloat = dotsCount > 1 ? CGFloat(dotsCount) * 7 + CGFloat(dotsCount - 1) * 5 + 8 : 0
        let totalWidth = 8 + btnSize + 6 + titleW + (dotsW > 0 ? 6 + dotsW : 0) + 6 + btnSize + 4 + btnSize + 8

        let barY = pillFrame.maxY + drawerBarGap
        drawerBarContainer.frame = CGRect(
            x: round(bounds.midX - totalWidth / 2),
            y: round(barY),
            width: round(totalWidth),
            height: drawerBarHeight
        )

        var x: CGFloat = 8
        let midY = drawerBarHeight / 2
        drawerPrevButton.frame = CGRect(x: x, y: midY - btnSize / 2, width: btnSize, height: btnSize)
        x += btnSize + 6

        drawerTitleLabel.frame = CGRect(
            x: x,
            y: midY - drawerTitleLabel.frame.height / 2,
            width: titleW,
            height: drawerTitleLabel.frame.height
        )
        x += titleW

        if dotsW > 0 {
            x += 6
            drawerDotsStack.frame = CGRect(x: x, y: midY - 6, width: dotsW, height: 12)
            x += dotsW
        }

        x += 6
        drawerNextButton.frame = CGRect(x: x, y: midY - btnSize / 2, width: btnSize, height: btnSize)
        x += btnSize + 4
        drawerAddButton.frame = CGRect(x: x, y: midY - btnSize / 2, width: btnSize, height: btnSize)

        let now = ProcessInfo.processInfo.systemUptime
        let shouldShowTooltip = hoveredIndex != nil && now >= drawerBannerForceVisibleUntil && !isDragInProgress
        drawerBarContainer.alphaValue = shouldShowTooltip ? 0.0 : 1.0
    }

    private func layoutTooltip(pillFrame: CGRect) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let idx = hoveredIndex,
              idx >= 0 && idx < itemViews.count,
              idx < currentLayout.items.count,
              now >= drawerBannerForceVisibleUntil,
              !isDragInProgress else {
            tooltipContainer.isHidden = true
            tooltipContainer.alphaValue = 0
            return
        }

        let item = itemViews[idx].item
        let layout = currentLayout.items[idx]
        tooltipLabel.stringValue = item.displayName
        tooltipLabel.sizeToFit()

        let padX: CGFloat = 10
        let padY: CGFloat = 4
        let tipW = min(bounds.width - 16, ceil(tooltipLabel.frame.width) + padX * 2)
        let tipH = ceil(tooltipLabel.frame.height) + padY * 2
        let iconTopY = pillFrame.minY + pillVerticalPadding + layout.size
        let tipY = max(pillFrame.maxY + 8, iconTopY + 8)
        let clampedX = min(max(8, layout.centerX - tipW / 2), bounds.width - tipW - 8)

        tooltipContainer.frame = CGRect(x: round(clampedX), y: round(tipY), width: round(tipW), height: round(tipH))
        tooltipLabel.frame = CGRect(x: padX, y: padY, width: tipW - padX * 2, height: tipH - padY * 2)
        tooltipContainer.isHidden = false
        tooltipContainer.alphaValue = 1
    }

    // MARK: - Pointer & Hover Handling

    public override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        updateHover(at: pt)
    }

    public override func mouseExited(with event: NSEvent) {
        clearHoverState()
    }

    private func updateHover(at point: CGPoint) {
        let interactivePillZone = shadowContainer.frame.insetBy(dx: -12, dy: -16)
        if interactivePillZone.contains(point), !itemViews.isEmpty {
            hoverX = point.x
            hoveredIndex = hitTestItemIndex(at: point)
            updateLayout(animated: false)
        } else {
            if hoverX != nil || hoveredIndex != nil {
                hoverX = nil
                hoveredIndex = nil
                updateLayout(animated: true)
            }
        }
    }

    private func hitTestItemIndex(at point: CGPoint) -> Int? {
        for (idx, tile) in itemViews.enumerated() {
            if tile.frame.insetBy(dx: -4, dy: -6).contains(point) {
                return idx
            }
        }
        return nil
    }

    public override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        mouseDownPoint = pt
        mouseDownItemIndex = hitTestItemIndex(at: pt)
    }

    public override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint,
              let itemIndex = mouseDownItemIndex,
              itemViews.indices.contains(itemIndex) else {
            return
        }
        let current = convert(event.locationInWindow, from: nil)
        let dist = hypot(current.x - start.x, current.y - start.y)
        guard dist >= 5 else { return }

        // Start internal drag session for reordering or drag-out removal.
        let tile = itemViews[itemIndex]
        draggingSourceIndex = itemIndex
        isDragInProgress = true
        delegate?.dockContentView(self, interactionStateChanged: true)

        let pbItem = NSPasteboardItem()
        pbItem.setString(String(itemIndex), forType: Self.internalDragType)

        let dragItem = NSDraggingItem(pasteboardWriter: pbItem)
        let dragImage = IconCache.shared.icon(forPath: tile.item.path)
        let sz = CGFloat(store.settings.iconSize)
        dragItem.setDraggingFrame(
            CGRect(x: current.x - sz / 2, y: current.y - sz / 2, width: sz, height: sz),
            contents: dragImage
        )

        mouseDownPoint = nil
        mouseDownItemIndex = nil
        beginDraggingSession(with: [dragItem], event: event, source: self)
    }

    public override func mouseUp(with event: NSEvent) {
        defer {
            mouseDownPoint = nil
            mouseDownItemIndex = nil
        }
        guard let itemIndex = mouseDownItemIndex,
              itemViews.indices.contains(itemIndex) else {
            return
        }
        let pt = convert(event.locationInWindow, from: nil)
        guard hitTestItemIndex(at: pt) == itemIndex else { return }

        let tile = itemViews[itemIndex]
        if tile.item.kind == .application {
            tile.playBounceAnimation()
        }

        let rectInWindow = convert(tile.frame, to: nil)
        let anchorInScreen = window?.convertToScreen(rectInWindow) ?? rectInWindow
        delegate?.dockContentView(self, didClickItem: tile.item, anchorRectInScreen: anchorInScreen)
    }

    // MARK: - Context Menu

    public override func rightMouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let menu = NSMenu()
        menu.autoenablesItems = false

        if let idx = hitTestItemIndex(at: pt), itemViews.indices.contains(idx) {
            let tile = itemViews[idx]
            populateItemMenu(menu, for: tile)
        } else {
            populateBackgroundMenu(menu)
        }

        isContextMenuOpen = true
        delegate?.dockContentView(self, interactionStateChanged: true)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
        isContextMenuOpen = false
        delegate?.dockContentView(self, interactionStateChanged: false)
    }

    private func populateItemMenu(_ menu: NSMenu, for tile: DockItemTileView) {
        let item = tile.item

        let openTitle = item.kind == .folder && item.folderDisplayMode == .stackGrid
            ? localizer.tr("context.open_as_stack")
            : localizer.tr("context.open")
        let openItem = NSMenuItem(title: openTitle, action: #selector(ctxOpenItem(_:)), keyEquivalent: "")
        openItem.target = self
        openItem.representedObject = tile
        menu.addItem(openItem)

        if item.kind == .folder {
            let finderItem = NSMenuItem(title: localizer.tr("context.open_in_finder"), action: #selector(ctxOpenInFinder(_:)), keyEquivalent: "")
            finderItem.target = self
            finderItem.representedObject = item
            menu.addItem(finderItem)

            let modeParent = NSMenuItem(title: localizer.tr("context.folder_click_mode"), action: nil, keyEquivalent: "")
            let modeSubmenu = NSMenu()
            let stackOpt = NSMenuItem(title: localizer.tr("context.folder_mode_stack"), action: #selector(ctxSetFolderModeStack(_:)), keyEquivalent: "")
            stackOpt.target = self
            stackOpt.representedObject = item
            stackOpt.state = item.folderDisplayMode == .stackGrid ? .on : .off
            modeSubmenu.addItem(stackOpt)

            let finderOpt = NSMenuItem(title: localizer.tr("context.folder_mode_finder"), action: #selector(ctxSetFolderModeFinder(_:)), keyEquivalent: "")
            finderOpt.target = self
            finderOpt.representedObject = item
            finderOpt.state = item.folderDisplayMode == .finder ? .on : .off
            modeSubmenu.addItem(finderOpt)

            modeParent.submenu = modeSubmenu
            menu.addItem(modeParent)
        } else {
            let revealItem = NSMenuItem(title: localizer.tr("context.reveal_in_finder"), action: #selector(ctxRevealInFinder(_:)), keyEquivalent: "")
            revealItem.target = self
            revealItem.representedObject = item
            menu.addItem(revealItem)
        }

        if store.drawers.count > 1 {
            let moveParent = NSMenuItem(title: localizer.tr("context.move_to_drawer"), action: nil, keyEquivalent: "")
            let moveSubmenu = NSMenu()
            for (dIdx, drawer) in store.drawers.enumerated() where dIdx != store.activeDrawerIndex {
                let targetItem = NSMenuItem(title: drawer.name, action: #selector(ctxMoveItemToDrawer(_:)), keyEquivalent: "")
                targetItem.target = self
                targetItem.representedObject = MoveItemPayload(item: item, targetDrawerIndex: dIdx)
                moveSubmenu.addItem(targetItem)
            }
            moveParent.submenu = moveSubmenu
            menu.addItem(moveParent)
        }

        if item.kind == .application, runningApps.isRunning(path: item.path) {
            menu.addItem(.separator())
            let hideItem = NSMenuItem(title: localizer.tr("context.hide_app"), action: #selector(ctxHideApp(_:)), keyEquivalent: "")
            hideItem.target = self
            hideItem.representedObject = item
            menu.addItem(hideItem)

            let quitItem = NSMenuItem(title: localizer.tr("context.quit_app"), action: #selector(ctxQuitApp(_:)), keyEquivalent: "")
            quitItem.target = self
            quitItem.representedObject = item
            menu.addItem(quitItem)
        }

        menu.addItem(.separator())
        let removeItem = NSMenuItem(title: localizer.tr("context.remove_from_drawer"), action: #selector(ctxRemoveItem(_:)), keyEquivalent: "")
        removeItem.target = self
        removeItem.representedObject = item
        menu.addItem(removeItem)
    }

    private func populateBackgroundMenu(_ menu: NSMenu) {
        let addItems = NSMenuItem(title: localizer.tr("context.add_items"), action: #selector(handleAddButtonClicked), keyEquivalent: "")
        addItems.target = self
        menu.addItem(addItems)

        let newDrawer = NSMenuItem(title: localizer.tr("context.new_drawer"), action: #selector(ctxNewDrawer), keyEquivalent: "")
        newDrawer.target = self
        menu.addItem(newDrawer)

        let renameDrawer = NSMenuItem(title: localizer.tr("context.rename_drawer"), action: #selector(ctxRenameDrawer), keyEquivalent: "")
        renameDrawer.target = self
        menu.addItem(renameDrawer)

        if store.drawers.count > 1 {
            let deleteDrawer = NSMenuItem(title: localizer.tr("context.delete_drawer"), action: #selector(ctxDeleteDrawer), keyEquivalent: "")
            deleteDrawer.target = self
            menu.addItem(deleteDrawer)
        }

        menu.addItem(.separator())
        let settings = NSMenuItem(title: localizer.tr("context.settings"), action: #selector(ctxOpenSettings), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)
    }

    // MARK: - Drag & Drop Destination

    public override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        isDragInProgress = true
        delegate?.dockContentView(self, interactionStateChanged: true)
        return updateDragFeedback(sender)
    }

    public override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateDragFeedback(sender)
    }

    public override func draggingExited(_ sender: NSDraggingInfo?) {
        dropHighlightAppIndex = nil
        dropInsertionIndex = nil
        insertionIndicator.isHidden = true
        hoverX = nil
        updateLayout(animated: true)
    }

    public override func draggingEnded(_ sender: NSDraggingInfo) {
        isDragInProgress = false
        dropHighlightAppIndex = nil
        dropInsertionIndex = nil
        insertionIndicator.isHidden = true
        delegate?.dockContentView(self, interactionStateChanged: false)
    }

    public override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer {
            isDragInProgress = false
            dropHighlightAppIndex = nil
            dropInsertionIndex = nil
            insertionIndicator.isHidden = true
            delegate?.dockContentView(self, interactionStateChanged: false)
        }

        let pb = sender.draggingPasteboard

        // Internal item reorder
        if let rawIdx = pb.string(forType: Self.internalDragType), let sourceIdx = Int(rawIdx) {
            let rawDest = dropInsertionIndex ?? itemViews.count
            let adjustedDest = rawDest > sourceIdx ? rawDest - 1 : rawDest
            let boundedDest = max(0, min(adjustedDest, max(0, itemViews.count - 1)))
            if sourceIdx != boundedDest {
                delegate?.dockContentView(self, didReorderItemFrom: sourceIdx, to: boundedDest)
            }
            return true
        }

        // External file / app / folder drop
        guard let urls = extractFileURLs(from: pb), !urls.isEmpty else {
            return false
        }

        if let appIdx = dropHighlightAppIndex, itemViews.indices.contains(appIdx) {
            let appItem = itemViews[appIdx].item
            itemViews[appIdx].playBounceAnimation()
            delegate?.dockContentView(self, didDropExternalURLs: urls, ontoApp: appItem)
            return true
        }

        let insertAt = dropInsertionIndex ?? itemViews.count
        delegate?.dockContentView(self, didDropExternalURLs: urls, atIndex: insertAt)
        return true
    }

    private func updateDragFeedback(_ sender: NSDraggingInfo) -> NSDragOperation {
        let pt = convert(sender.draggingLocation, from: nil)
        hoverX = pt.x

        let pb = sender.draggingPasteboard
        let isInternal = pb.string(forType: Self.internalDragType) != nil

        if !isInternal,
           let urls = extractFileURLs(from: pb),
           !urls.isEmpty,
           !urls.allSatisfy({ $0.pathExtension.lowercased() == "app" }),
           let appIdx = hitTestAppCenterIndex(at: pt) {
            dropHighlightAppIndex = appIdx
            dropInsertionIndex = nil
            updateLayout(animated: false)
            return .copy
        }

        dropHighlightAppIndex = nil
        dropInsertionIndex = computeInsertionIndex(forX: pt.x)
        updateLayout(animated: false)
        return isInternal ? .move : .copy
    }

    private func hitTestAppCenterIndex(at point: CGPoint) -> Int? {
        for (idx, tile) in itemViews.enumerated() where tile.item.kind == .application {
            let coreRect = tile.frame.insetBy(dx: tile.frame.width * 0.22, dy: 0)
            if coreRect.contains(point) {
                return idx
            }
        }
        return nil
    }

    private func computeInsertionIndex(forX x: CGFloat) -> Int {
        for layout in currentLayout.items {
            if x < layout.centerX {
                return layout.index
            }
        }
        return currentLayout.items.count
    }

    private func extractFileURLs(from pb: NSPasteboard) -> [URL]? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return pb.readObjects(forClasses: [NSURL.self], options: options) as? [URL]
    }

    // MARK: - NSDraggingSource

    public func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.move, .delete] : .delete
    }

    public func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let sourceIdx = draggingSourceIndex
        draggingSourceIndex = nil
        isDragInProgress = false
        dropInsertionIndex = nil
        insertionIndicator.isHidden = true
        delegate?.dockContentView(self, interactionStateChanged: false)

        guard operation == [],
              let idx = sourceIdx,
              itemViews.indices.contains(idx),
              let win = window else {
            return
        }

        // Remove item if dragged well away from the dock pill (classic macOS Dock drag-out removal).
        let pillInScreen = win.convertToScreen(shadowContainer.frame)
        if !pillInScreen.insetBy(dx: -48, dy: -48).contains(screenPoint) {
            let item = itemViews[idx].item
            delegate?.dockContentView(self, didDragRemoveItem: item)
        }
    }

    // MARK: - Actions

    @objc private func handlePrevDrawerClicked() {
        delegate?.dockContentView(self, didRequestSwitchDrawer: -1)
    }

    @objc private func handleNextDrawerClicked() {
        delegate?.dockContentView(self, didRequestSwitchDrawer: 1)
    }

    @objc private func handleAddButtonClicked() {
        delegate?.dockContentView(self, didRequestAddItems: ())
    }

    @objc private func handleDotClicked(_ sender: DrawerDotButton) {
        delegate?.dockContentView(self, didRequestSelectDrawer: sender.drawerIndex)
    }

    @objc private func ctxOpenItem(_ sender: NSMenuItem) {
        guard let tile = sender.representedObject as? DockItemTileView else { return }
        let rectInWindow = convert(tile.frame, to: nil)
        let anchor = window?.convertToScreen(rectInWindow) ?? rectInWindow
        if tile.item.kind == .folder && tile.item.folderDisplayMode == .stackGrid {
            delegate?.dockContentView(self, didRequestOpenAsStack: tile.item, anchorRectInScreen: anchor)
        } else {
            delegate?.dockContentView(self, didClickItem: tile.item, anchorRectInScreen: anchor)
        }
    }

    @objc private func ctxOpenInFinder(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? DockItem else { return }
        delegate?.dockContentView(self, didRequestOpenInFinder: item)
    }

    @objc private func ctxRevealInFinder(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? DockItem else { return }
        delegate?.dockContentView(self, didRequestRevealInFinder: item)
    }

    @objc private func ctxSetFolderModeStack(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? DockItem else { return }
        delegate?.dockContentView(self, didRequestSetFolderMode: .stackGrid, for: item)
    }

    @objc private func ctxSetFolderModeFinder(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? DockItem else { return }
        delegate?.dockContentView(self, didRequestSetFolderMode: .finder, for: item)
    }

    @objc private func ctxMoveItemToDrawer(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? MoveItemPayload else { return }
        delegate?.dockContentView(self, didRequestMoveItem: payload.item, toDrawerIndex: payload.targetDrawerIndex)
    }

    @objc private func ctxHideApp(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? DockItem else { return }
        delegate?.dockContentView(self, didRequestHideApp: item)
    }

    @objc private func ctxQuitApp(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? DockItem else { return }
        delegate?.dockContentView(self, didRequestQuitApp: item)
    }

    @objc private func ctxRemoveItem(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? DockItem else { return }
        delegate?.dockContentView(self, didRequestRemoveItem: item)
    }

    @objc private func ctxNewDrawer() {
        delegate?.dockContentView(self, didRequestNewDrawer: ())
    }

    @objc private func ctxRenameDrawer() {
        delegate?.dockContentView(self, didRequestRenameCurrentDrawer: ())
    }

    @objc private func ctxDeleteDrawer() {
        delegate?.dockContentView(self, didRequestDeleteCurrentDrawer: ())
    }

    @objc private func ctxOpenSettings() {
        delegate?.dockContentView(self, didRequestSettings: ())
    }
}

private final class MoveItemPayload: NSObject {
    let item: DockItem
    let targetDrawerIndex: Int

    init(item: DockItem, targetDrawerIndex: Int) {
        self.item = item
        self.targetDrawerIndex = targetDrawerIndex
    }
}

@MainActor
private final class DrawerDotButton: NSButton {
    let drawerIndex: Int

    init(index: Int, isActive: Bool) {
        self.drawerIndex = index
        super.init(frame: NSRect(x: 0, y: 0, width: 7, height: 7))
        isBordered = false
        title = ""
        wantsLayer = true
        layer?.cornerRadius = 3.5
        layer?.backgroundColor = isActive
            ? NSColor.labelColor.withAlphaComponent(0.92).cgColor
            : NSColor.labelColor.withAlphaComponent(0.28).cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 7, height: 7)
    }
}

@MainActor
private final class DockItemTileView: NSView {
    let item: DockItem

    private let imageView = NSImageView()
    private let runningDot = NSView()
    private let highlightRing = CALayer()

    init(item: DockItem, icon: NSImage, isRunning: Bool) {
        self.item = item
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false

        imageView.image = icon
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        addSubview(imageView)

        highlightRing.borderWidth = 2.5
        highlightRing.borderColor = NSColor.controlAccentColor.cgColor
        highlightRing.cornerRadius = 12
        highlightRing.isHidden = true
        layer?.addSublayer(highlightRing)

        runningDot.wantsLayer = true
        runningDot.layer?.cornerRadius = 2.2
        runningDot.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.78).cgColor
        runningDot.isHidden = !isRunning
        addSubview(runningDot)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        let iconSide = min(bounds.width, max(0, bounds.height - 6))
        imageView.frame = CGRect(
            x: (bounds.width - iconSide) / 2,
            y: 6,
            width: iconSide,
            height: iconSide
        )
        highlightRing.frame = imageView.frame.insetBy(dx: -3, dy: -3)
        highlightRing.cornerRadius = max(8, iconSide * 0.22)

        let dotSize: CGFloat = 4.4
        runningDot.frame = CGRect(
            x: (bounds.width - dotSize) / 2,
            y: 0,
            width: dotSize,
            height: dotSize
        )
    }

    func setRunning(_ running: Bool) {
        runningDot.isHidden = !running
    }

    func setDropHighlighted(_ highlighted: Bool) {
        highlightRing.isHidden = !highlighted
    }

    func playBounceAnimation() {
        let bounce = CAKeyframeAnimation(keyPath: "transform.translation.y")
        bounce.values = [0, 14, 0, 7, 0]
        bounce.keyTimes = [0, 0.28, 0.56, 0.78, 1.0]
        bounce.duration = 0.46
        bounce.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        imageView.layer?.add(bounce, forKey: "dockBounce")
    }
}
