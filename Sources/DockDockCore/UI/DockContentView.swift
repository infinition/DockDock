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
    func dockContentView(_ view: DockContentView, didRequestAddSingleURL url: URL)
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
    private static let legacyFilenamesType = NSPasteboard.PasteboardType("NSFilenamesPboardType")

    public weak var delegate: DockContentViewDelegate?

    private var store: DockStore
    private let localizer: Localizer
    private let runningApps: RunningAppsMonitor

    // Visual layers & subviews
    private let shadowContainer = NSView()
    private let glassPill = GlassBackdropView(cornerRadius: 21, glassClarity: 0.92)
    private let itemsHostView = NSView()
    private let insertionIndicator = NSView()
    private let emptyHintLabel = NSTextField(labelWithString: "")
    private let emptyAddButton = NSButton()

    // Tooltip pill (native macOS glass label above hovered icon)
    private let tooltipContainer = GlassBackdropView(cornerRadius: 8, glassClarity: 0.85)
    private let tooltipLabel = NSTextField(labelWithString: "")

    // Optional drawer bar capsule (hidden by default for pure macOS Dock look)
    private let drawerBarContainer = GlassBackdropView(cornerRadius: 12, glassClarity: 0.85)
    private let drawerPrevButton = NSButton()
    private let drawerTitleLabel = NSTextField(labelWithString: "")
    private let drawerDotsStack = NSStackView()
    private let drawerNextButton = NSButton()
    private let drawerAddButton = NSButton()

    private var itemViews: [DockItemTileView] = []
    private var restingLayout = DockRowLayout(items: [], totalContentWidth: 0, maxItemHeight: 54)
    private var hoverX: CGFloat?
    private var hoveredIndex: Int?
    private var dropHighlightAppIndex: Int?
    private var dropInsertionIndex: Int?
    private var currentBaseIconSize: CGFloat = 54
    private var restingPillWidth: CGFloat = 240
    private var currentPillWidth: CGFloat = 240
    private var targetPillWidth: CGFloat = 240
    private var currentPillHeight: CGFloat = 72

    // 120fps critically-damped hover zoom animator (runs ONLY while actively animating; 0% CPU at rest)
    private var zoomTimer: Timer?
    private var lastZoomTickTime: TimeInterval = 0

    private var mouseDownPoint: CGPoint?
    private var mouseDownItemIndex: Int?
    private var draggingSourceIndex: Int?
    private var isContextMenuOpen = false
    private var isDragInProgress = false
    private var trackingArea: NSTrackingArea?

    // Geometry constants tuned to match native macOS Dock proportions
    private let pillBottomInset: CGFloat = 12
    private let pillHorizontalPadding: CGFloat = 14
    private let pillVerticalPadding: CGFloat = 9
    private let iconSpacing: CGFloat = 11
    private let drawerBarHeight: CGFloat = 24
    private let drawerBarGap: CGFloat = 8

    public var glassPillFrameInWindow: CGRect {
        shadowContainer.frame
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
        registerForDraggedTypes([.fileURL, Self.legacyFilenamesType, Self.internalDragType])
        reloadData(animatedSlideDirection: 0)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        // Soft ambient drop shadow only for macOS 14/15 fallback; native NSGlassEffectView renders its own shadow.
        shadowContainer.wantsLayer = true
        shadowContainer.layer?.masksToBounds = false
        if !glassPill.isNativeLiquidGlassActive {
            shadowContainer.layer?.shadowColor = NSColor.black.cgColor
            shadowContainer.layer?.shadowOpacity = 0.28
            shadowContainer.layer?.shadowRadius = 20
            shadowContainer.layer?.shadowOffset = CGSize(width: 0, height: -6)
        }
        addSubview(shadowContainer)

        shadowContainer.addSubview(glassPill)

        // Items host (icons magnify upward smoothly without clipping or resizing the pill)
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

        // Optional drawer bar (hidden by default)
        drawerBarContainer.isHidden = true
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

        // Floating tooltip pill matching macOS Dock icon tooltip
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

    public func resolvedBaseIconSize(for screen: NSScreen? = nil) -> CGFloat {
        if store.settings.matchNativeDockSize {
            return NativeDockGeometry.renderedIconSize(for: screen ?? window?.screen)
        }
        return CGFloat(store.settings.iconSize)
    }

    public func preferredPanelSize(maxWidth: CGFloat, screen: NSScreen? = nil) -> CGSize {
        let base = resolvedBaseIconSize(for: screen)
        let maxScale = store.settings.magnificationEnabled ? CGFloat(store.settings.magnificationScale) : 1.0
        let itemCount = store.activeDrawer.items.count

        // Fixed resting width + small horizontal outer padding so magnified edge icons never clip the panel.
        let restingIconsWidth: CGFloat
        if itemCount == 0 {
            restingIconsWidth = 228
        } else {
            restingIconsWidth = CGFloat(itemCount) * base + CGFloat(max(0, itemCount - 1)) * iconSpacing
        }

        let sideEdgeOverflow: CGFloat
        switch store.settings.hoverEffect {
        case .dockWave:
            sideEdgeOverflow = ceil(base * (maxScale - 1.0) * 2.2) + 36
        case .fixedZoom:
            sideEdgeOverflow = ceil(base * (maxScale - 1.0)) + 24
        case .none:
            sideEdgeOverflow = 24
        }
        let desiredWidth = max(280, restingIconsWidth + pillHorizontalPadding * 2 + sideEdgeOverflow * 2)
        let clampedWidth = min(maxWidth, desiredWidth)

        let maxIconH = base * maxScale + 12
        let desiredHeight = pillBottomInset + pillVerticalPadding * 2 + maxIconH + 46
        return CGSize(width: ceil(clampedWidth), height: ceil(desiredHeight))
    }

    public func reloadData(animatedSlideDirection direction: Int = 0) {
        let drawer = store.activeDrawer

        if direction != 0 {
            animateHorizontalSlide(direction: direction)
        }

        stopZoomAnimator()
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
        updateStaticLayout()
        updateZoomTargets()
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
        updateZoomTargets()
        updateTooltipVisibility()
        updateDrawerBarVisibility()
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
        let showBar = store.settings.showDrawerBar
        drawerBarContainer.isHidden = !showBar
        guard showBar else { return }

        let drawer = store.activeDrawer
        let total = store.drawers.count
        let activeIdx = store.activeDrawerIndex

        drawerTitleLabel.stringValue = drawer.name
        drawerTitleLabel.sizeToFit()

        let canCycle = total > 1
        drawerPrevButton.isEnabled = canCycle
        drawerPrevButton.alphaValue = canCycle ? 1.0 : 0.35
        drawerNextButton.isEnabled = canCycle
        drawerNextButton.alphaValue = canCycle ? 1.0 : 0.35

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
        updateStaticLayout()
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

    /// Lays out the fixed-size glass pill and resting icon slots.
    /// Never changes pill width or height during hover magnification.
    public func updateStaticLayout() {
        let baseSize = resolvedBaseIconSize()
        let centerX = bounds.midX
        let count = itemViews.count

        let maxAvailableIconsWidth = max(120, bounds.width - pillHorizontalPadding * 2 - 36)
        var effectiveBaseSize = baseSize
        if count > 0 {
            let needed = CGFloat(count) * baseSize + CGFloat(max(0, count - 1)) * iconSpacing
            if needed > maxAvailableIconsWidth {
                effectiveBaseSize = max(28, (maxAvailableIconsWidth - CGFloat(max(0, count - 1)) * iconSpacing) / CGFloat(count))
            }
        }
        currentBaseIconSize = effectiveBaseSize

        restingLayout = MagnificationMath.computeFixedSlotLayout(
            itemCount: count,
            baseSize: effectiveBaseSize,
            spacing: iconSpacing,
            maxScale: CGFloat(store.settings.magnificationScale),
            magnificationEnabled: false,
            hoverX: nil,
            containerCenterX: centerX
        )

        let isEmpty = count == 0
        let contentWidth = isEmpty ? 228 : restingLayout.totalContentWidth
        let pillWidth = min(bounds.width - 16, max(120, contentWidth + pillHorizontalPadding * 2))
        let pillHeight = effectiveBaseSize + pillVerticalPadding * 2
        restingPillWidth = pillWidth
        currentPillWidth = pillWidth
        targetPillWidth = pillWidth
        currentPillHeight = pillHeight

        let clarity = CGFloat(store.settings.glassClarity)
        glassPill.glassClarity = clarity
        tooltipContainer.glassClarity = min(clarity, 0.88)
        drawerBarContainer.glassClarity = min(clarity, 0.88)

        applyPillWidth(pillWidth)
        let pillFrame = shadowContainer.frame

        itemsHostView.frame = bounds

        let iconBaselineY = pillFrame.minY + pillVerticalPadding
        for (idx, tile) in itemViews.enumerated() where idx < restingLayout.items.count {
            let slot = restingLayout.items[idx]
            tile.frame = CGRect(
                x: round(slot.centerX - effectiveBaseSize / 2),
                y: round(iconBaselineY - 6),
                width: round(effectiveBaseSize),
                height: round(effectiveBaseSize + 6)
            )
            tile.setDropHighlighted(dropHighlightAppIndex == idx)
        }

        emptyHintLabel.isHidden = !isEmpty
        emptyAddButton.isHidden = !isEmpty
        if isEmpty {
            emptyHintLabel.sizeToFit()
            let addSize: CGFloat = 20
            let totalW = emptyHintLabel.frame.width + addSize + 8
            let startX = pillFrame.midX - totalW / 2
            emptyHintLabel.frame = CGRect(
                x: startX,
                y: pillFrame.midY - emptyHintLabel.frame.height / 2,
                width: emptyHintLabel.frame.width,
                height: emptyHintLabel.frame.height
            )
            emptyAddButton.frame = CGRect(
                x: emptyHintLabel.frame.maxX + 6,
                y: pillFrame.midY - addSize / 2,
                width: addSize,
                height: addSize
            )
        }

        layoutInsertionIndicator(pillFrame: pillFrame)
        layoutDrawerBar(pillFrame: pillFrame)
        updateTooltipPosition()
    }

    private func applyPillWidth(_ width: CGFloat) {
        let clampedW = min(bounds.width - 16, max(120, width))
        let pillFrame = CGRect(
            x: round(bounds.midX - clampedW / 2),
            y: pillBottomInset,
            width: round(clampedW),
            height: round(currentPillHeight)
        )
        let cornerRadius = min(23, round(currentPillHeight * 0.30))
        shadowContainer.frame = pillFrame
        glassPill.frame = shadowContainer.bounds
        glassPill.cornerRadius = cornerRadius
        if !glassPill.isNativeLiquidGlassActive {
            shadowContainer.layer?.shadowPath = CGPath(
                roundedRect: shadowContainer.bounds,
                cornerWidth: cornerRadius,
                cornerHeight: cornerRadius,
                transform: nil
            )
        }
    }

    // MARK: - 120fps Smooth Hover Magnification (Fixed Zoom or macOS Dock Wave)

    private func updateZoomTargets() {
        let effect = store.settings.hoverEffect
        let maxScale = CGFloat(store.settings.magnificationScale)

        switch effect {
        case .none:
            targetPillWidth = restingPillWidth
            for (idx, tile) in itemViews.enumerated() {
                tile.targetScale = 1.0
                tile.targetOffsetX = 0
                tile.setDropHighlighted(dropHighlightAppIndex == idx)
            }

        case .fixedZoom:
            targetPillWidth = restingPillWidth
            for (idx, tile) in itemViews.enumerated() where idx < restingLayout.items.count {
                let slot = restingLayout.items[idx]
                let targetScale: CGFloat
                if let hx = hoverX {
                    targetScale = MagnificationMath.scale(
                        distance: hx - slot.centerX,
                        baseSize: currentBaseIconSize,
                        maxScale: maxScale,
                        enabled: true
                    )
                } else {
                    targetScale = 1.0
                }
                tile.targetScale = targetScale
                tile.targetOffsetX = 0
                tile.setDropHighlighted(dropHighlightAppIndex == idx)
            }

        case .dockWave:
            // Keep the glass bar width strictly constant while icons ripple smoothly in a wave inside it.
            targetPillWidth = restingPillWidth
            if let hx = hoverX, !itemViews.isEmpty {
                let wave = MagnificationMath.computeFixedWidthWaveLayout(
                    itemCount: itemViews.count,
                    baseSize: currentBaseIconSize,
                    spacing: iconSpacing,
                    maxScale: maxScale,
                    magnificationEnabled: true,
                    hoverX: hx,
                    containerCenterX: bounds.midX
                )
                for (idx, tile) in itemViews.enumerated() where idx < restingLayout.items.count && idx < wave.items.count {
                    tile.targetScale = wave.items[idx].scale
                    tile.targetOffsetX = wave.items[idx].centerX - restingLayout.items[idx].centerX
                    tile.setDropHighlighted(dropHighlightAppIndex == idx)
                }
            } else {
                for (idx, tile) in itemViews.enumerated() {
                    tile.targetScale = 1.0
                    tile.targetOffsetX = 0
                    tile.setDropHighlighted(dropHighlightAppIndex == idx)
                }
            }
        }

        ensureZoomAnimatorRunning()
    }

    private func ensureZoomAnimatorRunning() {
        guard zoomTimer == nil, !itemViews.isEmpty else { return }
        lastZoomTickTime = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.stepZoomAnimation()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        zoomTimer = timer
    }

    private func stopZoomAnimator() {
        zoomTimer?.invalidate()
        zoomTimer = nil
    }

    private func stepZoomAnimation() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(max(now - lastZoomTickTime, 1.0 / 240.0), 1.0 / 30.0)
        lastZoomTickTime = now

        // Critically-damped exponential smoothing (fluid at 60Hz and 120Hz ProMotion).
        let smoothing = CGFloat(1.0 - exp(-dt * 22.0))
        var anyActive = false

        let pillDiff = targetPillWidth - currentPillWidth
        if abs(pillDiff) > 0.25 {
            currentPillWidth += pillDiff * smoothing
            applyPillWidth(currentPillWidth)
            anyActive = true
        } else if currentPillWidth != targetPillWidth {
            currentPillWidth = targetPillWidth
            applyPillWidth(currentPillWidth)
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for tile in itemViews {
            if tile.stepAnimation(smoothing: smoothing) {
                anyActive = true
            }
        }
        CATransaction.commit()

        updateTooltipPosition()

        if !anyActive {
            stopZoomAnimator()
        }
    }

    private func layoutInsertionIndicator(pillFrame: CGRect) {
        guard let insertIdx = dropInsertionIndex, !itemViews.isEmpty else {
            insertionIndicator.isHidden = true
            return
        }
        let indicatorX: CGFloat
        if insertIdx <= 0, let first = restingLayout.items.first {
            indicatorX = first.centerX - currentBaseIconSize / 2 - iconSpacing / 2
        } else if insertIdx >= restingLayout.items.count, let last = restingLayout.items.last {
            indicatorX = last.centerX + currentBaseIconSize / 2 + iconSpacing / 2
        } else {
            let prev = restingLayout.items[insertIdx - 1]
            let next = restingLayout.items[insertIdx]
            indicatorX = (prev.centerX + next.centerX) / 2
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
        drawerBarContainer.cornerRadius = drawerBarHeight / 2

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

        updateDrawerBarVisibility()
    }

    private func updateDrawerBarVisibility() {
        guard store.settings.showDrawerBar else {
            drawerBarContainer.isHidden = true
            return
        }
        let shouldHideWhilePointerIsOnDock = hoverX != nil && !isDragInProgress
        let targetAlpha: CGFloat = shouldHideWhilePointerIsOnDock ? 0.0 : 1.0
        if drawerBarContainer.alphaValue != targetAlpha {
            drawerBarContainer.alphaValue = targetAlpha
        }
    }

    private func updateTooltipVisibility() {
        guard let idx = hoveredIndex,
              idx >= 0 && idx < itemViews.count,
              !isDragInProgress else {
            if !tooltipContainer.isHidden {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.10
                    tooltipContainer.animator().alphaValue = 0
                }, completionHandler: { [weak self] in
                    Task { @MainActor in
                        if self?.hoveredIndex == nil {
                            self?.tooltipContainer.isHidden = true
                        }
                    }
                })
            }
            return
        }

        tooltipLabel.stringValue = itemViews[idx].item.displayName
        tooltipLabel.sizeToFit()
        updateTooltipPosition()

        if tooltipContainer.isHidden || tooltipContainer.alphaValue < 0.99 {
            tooltipContainer.isHidden = false
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.10
                tooltipContainer.animator().alphaValue = 1
            }
        }
    }

    private func updateTooltipPosition() {
        guard let idx = hoveredIndex,
              idx >= 0 && idx < itemViews.count,
              idx < restingLayout.items.count,
              !isDragInProgress else {
            return
        }

        let tile = itemViews[idx]
        let slot = restingLayout.items[idx]
        let pillFrame = shadowContainer.frame

        let padX: CGFloat = 10
        let padY: CGFloat = 4
        let tipW = min(bounds.width - 16, ceil(tooltipLabel.frame.width) + padX * 2)
        let tipH = ceil(tooltipLabel.frame.height) + padY * 2

        let scaledHeight = currentBaseIconSize * tile.currentScale + tile.currentLiftY
        let iconTopY = pillFrame.minY + pillVerticalPadding + scaledHeight
        let tipY = max(pillFrame.maxY + 8, iconTopY + 8)
        let visualCenterX = slot.centerX + tile.currentOffsetX
        let clampedX = min(max(8, visualCenterX - tipW / 2), bounds.width - tipW - 8)

        tooltipContainer.frame = CGRect(x: round(clampedX), y: round(tipY), width: round(tipW), height: round(tipH))
        tooltipContainer.cornerRadius = 8
        tooltipLabel.frame = CGRect(x: padX, y: padY, width: tipW - padX * 2, height: tipH - padY * 2)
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
            let newHovered = hitTestItemIndex(at: point)
            let hoverIndexChanged = newHovered != hoveredIndex
            hoveredIndex = newHovered
            updateZoomTargets()
            if hoverIndexChanged {
                updateTooltipVisibility()
            } else {
                updateTooltipPosition()
            }
            updateDrawerBarVisibility()
        } else if hoverX != nil || hoveredIndex != nil {
            hoverX = nil
            hoveredIndex = nil
            updateZoomTargets()
            updateTooltipVisibility()
            updateDrawerBarVisibility()
        }
    }

    private func hitTestItemIndex(at point: CGPoint) -> Int? {
        for (idx, tile) in itemViews.enumerated() {
            let shifted = tile.frame.offsetBy(dx: tile.currentOffsetX, dy: 0).insetBy(dx: -4, dy: -12)
            if shifted.contains(point) {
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

        let tile = itemViews[itemIndex]
        draggingSourceIndex = itemIndex
        isDragInProgress = true
        delegate?.dockContentView(self, interactionStateChanged: true)

        let pbItem = NSPasteboardItem()
        pbItem.setString(String(itemIndex), forType: Self.internalDragType)

        let dragItem = NSDraggingItem(pasteboardWriter: pbItem)
        let dragImage = IconCache.shared.icon(forPath: tile.item.path)
        let sz = currentBaseIconSize
        dragItem.setDraggingFrame(
            CGRect(x: current.x - sz / 2, y: current.y - sz / 2, width: sz, height: sz),
            contents: dragImage
        )

        mouseDownPoint = nil
        mouseDownItemIndex = nil
        updateTooltipVisibility()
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

        let nativeDockURLs = NativeDockGeometry.nativeDockPersistentURLs()
        if !nativeDockURLs.isEmpty {
            let fromDockParent = NSMenuItem(title: localizer.tr("context.add_from_macos_dock"), action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for url in nativeDockURLs {
                let item = DockItem.from(url: url)
                let mi = NSMenuItem(title: item.displayName, action: #selector(ctxAddNativeDockURL(_:)), keyEquivalent: "")
                mi.target = self
                mi.representedObject = url
                let icon = IconCache.shared.icon(forPath: url.path)
                let smallIcon = icon.copy() as? NSImage ?? icon
                smallIcon.size = NSSize(width: 16, height: 16)
                mi.image = smallIcon
                sub.addItem(mi)
            }
            fromDockParent.submenu = sub
            menu.addItem(fromDockParent)
        }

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
        updateZoomTargets()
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

        if let rawIdx = pb.string(forType: Self.internalDragType), let sourceIdx = Int(rawIdx) {
            let rawDest = dropInsertionIndex ?? itemViews.count
            let adjustedDest = rawDest > sourceIdx ? rawDest - 1 : rawDest
            let boundedDest = max(0, min(adjustedDest, max(0, itemViews.count - 1)))
            if sourceIdx != boundedDest {
                delegate?.dockContentView(self, didReorderItemFrom: sourceIdx, to: boundedDest)
            }
            return true
        }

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
            layoutInsertionIndicator(pillFrame: shadowContainer.frame)
            updateZoomTargets()
            return .copy
        }

        dropHighlightAppIndex = nil
        dropInsertionIndex = computeInsertionIndex(forX: pt.x)
        layoutInsertionIndicator(pillFrame: shadowContainer.frame)
        updateZoomTargets()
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
        for layout in restingLayout.items {
            if x < layout.centerX {
                return layout.index
            }
        }
        return restingLayout.items.count
    }

    private func extractFileURLs(from pb: NSPasteboard) -> [URL]? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !urls.isEmpty {
            return urls
        }
        if let paths = pb.propertyList(forType: Self.legacyFilenamesType) as? [String], !paths.isEmpty {
            return paths.map { URL(fileURLWithPath: $0) }
        }
        return nil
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

    @objc private func ctxAddNativeDockURL(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        delegate?.dockContentView(self, didRequestAddSingleURL: url)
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

    var targetScale: CGFloat = 1.0
    var targetOffsetX: CGFloat = 0.0
    private(set) var currentScale: CGFloat = 1.0
    private(set) var currentOffsetX: CGFloat = 0.0
    private(set) var currentLiftY: CGFloat = 0.0

    private let iconLayer = CALayer()
    private let runningDot = NSView()
    private let highlightRing = CALayer()
    private let iconImage: NSImage

    init(item: DockItem, icon: NSImage, isRunning: Bool) {
        self.item = item
        self.iconImage = icon
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false

        // Anchor icon layer at bottom-center so scaling grows cleanly upward like the macOS Dock.
        iconLayer.anchorPoint = CGPoint(x: 0.5, y: 0.0)
        iconLayer.contentsGravity = .resizeAspect
        iconLayer.contents = icon.cgImage(forProposedRect: nil, context: nil, hints: nil)
        iconLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0
        iconLayer.shadowColor = NSColor.black.cgColor
        iconLayer.shadowOpacity = 0.16
        iconLayer.shadowRadius = 4
        iconLayer.shadowOffset = CGSize(width: 0, height: -2)
        layer?.addSublayer(iconLayer)

        highlightRing.borderWidth = 2.5
        highlightRing.borderColor = NSColor.controlAccentColor.cgColor
        highlightRing.cornerRadius = 12
        highlightRing.isHidden = true
        layer?.addSublayer(highlightRing)

        runningDot.wantsLayer = true
        runningDot.layer?.cornerRadius = 2.0
        runningDot.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.80).cgColor
        runningDot.isHidden = !isRunning
        addSubview(runningDot)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        let iconSide = min(bounds.width, max(0, bounds.height - 6))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        iconLayer.bounds = CGRect(x: 0, y: 0, width: iconSide, height: iconSide)
        iconLayer.position = CGPoint(x: bounds.midX, y: 6)
        iconLayer.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0

        highlightRing.frame = CGRect(x: (bounds.width - iconSide) / 2 - 3, y: 3, width: iconSide + 6, height: iconSide + 6)
        highlightRing.cornerRadius = max(8, iconSide * 0.22)
        CATransaction.commit()

        let dotSize: CGFloat = 4.0
        runningDot.frame = CGRect(
            x: (bounds.width - dotSize) / 2,
            y: 0,
            width: dotSize,
            height: dotSize
        )
    }

    /// Advances smooth damped hover magnification and horizontal wave offset by one display tick.
    /// Returns true while still interpolating toward target values.
    func stepAnimation(smoothing: CGFloat) -> Bool {
        let scaleDiff = targetScale - currentScale
        let offsetDiff = targetOffsetX - currentOffsetX
        var active = false

        if abs(scaleDiff) > 0.0012 {
            currentScale += scaleDiff * smoothing
            active = true
        } else if currentScale != targetScale {
            currentScale = targetScale
        }

        if abs(offsetDiff) > 0.15 {
            currentOffsetX += offsetDiff * smoothing
            active = true
        } else if currentOffsetX != targetOffsetX {
            currentOffsetX = targetOffsetX
        }

        applyTransform()
        return active
    }

    private func applyTransform() {
        let zoomProgress = max(0, currentScale - 1.0)
        currentLiftY = zoomProgress * 12.0

        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, currentOffsetX, currentLiftY, 0)
        t = CATransform3DScale(t, currentScale, currentScale, 1.0)
        iconLayer.transform = t

        runningDot.layer?.transform = CATransform3DMakeTranslation(currentOffsetX, 0, 0)

        // Elevate hovered icon cleanly above neighbors with deeper shadow.
        layer?.zPosition = zoomProgress * 100.0
        iconLayer.shadowOpacity = Float(0.16 + min(0.24, zoomProgress * 0.55))
        iconLayer.shadowRadius = 4.0 + zoomProgress * 14.0
    }

    func setRunning(_ running: Bool) {
        runningDot.isHidden = !running
    }

    func setDropHighlighted(_ highlighted: Bool) {
        highlightRing.isHidden = !highlighted
    }

    func playBounceAnimation() {
        let bounce = CAKeyframeAnimation(keyPath: "transform.translation.y")
        bounce.values = [currentLiftY, currentLiftY + 14, currentLiftY, currentLiftY + 7, currentLiftY]
        bounce.keyTimes = [0, 0.28, 0.56, 0.78, 1.0]
        bounce.duration = 0.46
        bounce.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        iconLayer.add(bounce, forKey: "dockBounce")
    }
}
