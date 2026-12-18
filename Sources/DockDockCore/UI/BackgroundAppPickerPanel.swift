import AppKit
import Foundation

@MainActor
private final class BackgroundAppPickerIcon: NSView {
    private let backplate = NSView()
    private let iconView = NSImageView()
    private let clickButton = NSButton()
    private let appIndex: Int
    private let onClick: (Int) -> Void

    init(application: NSRunningApplication, appIndex: Int, selected: Bool, onClick: @escaping (Int) -> Void) {
        self.appIndex = appIndex
        self.onClick = onClick
        super.init(frame: NSRect(x: 0, y: 0, width: 64, height: 66))
        wantsLayer = true
        layer?.masksToBounds = false

        backplate.frame = NSRect(x: 4, y: 2, width: 56, height: 60)
        backplate.wantsLayer = true
        backplate.layer?.cornerRadius = 16
        backplate.layer?.backgroundColor = selected
            ? NSColor.controlAccentColor.withAlphaComponent(0.20).cgColor
            : NSColor.clear.cgColor
        backplate.layer?.borderWidth = selected ? 1 : 0
        backplate.layer?.borderColor = selected
            ? NSColor.controlAccentColor.withAlphaComponent(0.55).cgColor
            : NSColor.clear.cgColor
        addSubview(backplate)

        let iconSize: CGFloat = selected ? 48 : 40
        iconView.image = application.icon ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.frame = NSRect(
            x: (bounds.width - iconSize) / 2,
            y: 8 + (48 - iconSize) / 2,
            width: iconSize,
            height: iconSize
        )
        let name = application.localizedName ?? application.bundleIdentifier
        iconView.toolTip = name
        iconView.setAccessibilityLabel(application.localizedName ?? application.bundleIdentifier ?? "App")
        addSubview(iconView)

        clickButton.frame = bounds
        clickButton.autoresizingMask = [.width, .height]
        clickButton.isBordered = false
        clickButton.title = ""
        clickButton.toolTip = name
        clickButton.setAccessibilityLabel(name ?? "App")
        clickButton.target = self
        clickButton.action = #selector(handleClick)
        addSubview(clickButton)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleClick() {
        onClick(appIndex)
    }
}

@MainActor
public final class BackgroundAppPickerPanel: NSPanel {
    private let glass = GlassBackdropView(cornerRadius: 24, glassClarity: 0.92)
    private let cardIcon = NSImageView()
    private let cardName = NSTextField(labelWithString: "")
    private let cardCount = NSTextField(labelWithString: "")
    private let cardHint = NSTextField(labelWithString: "")
    private let leftChevron = NSButton()
    private let rightChevron = NSButton()
    private let cardClickButton = NSButton()
    private let listViewport = NSView()
    private let listName = NSTextField(labelWithString: "")
    private let listCount = NSTextField(labelWithString: "")
    private let listHint = NSTextField(labelWithString: "")
    private let localizer: Localizer

    private var currentStyle: BackgroundAppPickerStyle = .focusedCard
    private var currentApplications: [NSRunningApplication] = []
    private var currentIndex = 0

    public var onSelectApplication: ((Int) -> Void)?
    public var onConfirmSelection: (() -> Void)?

    public init(localizer: Localizer) {
        self.localizer = localizer
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 430, height: 104),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)) + 4)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = false

        buildContent()
    }

    public func show(
        application: NSRunningApplication,
        applications: [NSRunningApplication],
        index: Int,
        count: Int,
        style: BackgroundAppPickerStyle,
        on screen: NSScreen,
        gap: CGFloat,
        clarity: CGFloat
    ) {
        currentApplications = applications
        currentIndex = index
        currentStyle = style
        glass.glassClarity = clarity

        let maxWidth = max(260, screen.frame.width - 32)
        let width: CGFloat
        let height: CGFloat
        if style == .horizontalBar {
            width = min(max(300, CGFloat(min(count, 7)) * 68 + 32), maxWidth)
            height = 126
        } else {
            width = min(430, maxWidth)
            height = 104
        }

        let metrics = NativeDockGeometry.metrics(for: screen)
        let frame = CGRect(
            x: round(screen.frame.midX - width / 2),
            y: round(metrics.dockTopY + gap + 10),
            width: width,
            height: height
        )
        setFrame(frame, display: true)
        updateSelection(application: application, index: index, count: count)
        layoutContent()
        alphaValue = 0
        orderFrontRegardless()
        OverlaySpaceManager.shared.attach(self)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            self.animator().alphaValue = 1
        }
    }

    public func update(
        application: NSRunningApplication,
        applications: [NSRunningApplication],
        index: Int,
        count: Int,
        style: BackgroundAppPickerStyle
    ) {
        currentApplications = applications
        currentIndex = index
        currentStyle = style
        updateSelection(application: application, index: index, count: count)
        layoutContent()
    }

    public func reassertVisibilityAfterSpaceChange() {
        guard isVisible else { return }
        orderFrontRegardless()
        OverlaySpaceManager.shared.attach(self)
    }

    public func dismissPicker() {
        OverlaySpaceManager.shared.detach(self)
        orderOut(nil)
    }

    private func buildContent() {
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 430, height: 104))
        content.wantsLayer = true
        content.layer?.masksToBounds = false
        content.autoresizingMask = [.width, .height]
        glass.frame = content.bounds
        glass.autoresizingMask = [.width, .height]
        content.addSubview(glass)

        cardIcon.imageScaling = .scaleProportionallyUpOrDown
        cardIcon.setContentHuggingPriority(.required, for: .horizontal)
        cardIcon.setContentHuggingPriority(.required, for: .vertical)
        content.addSubview(cardIcon)
        content.addSubview(cardName)
        content.addSubview(cardCount)
        content.addSubview(cardHint)

        cardClickButton.isBordered = false
        cardClickButton.title = ""
        cardClickButton.target = self
        cardClickButton.action = #selector(confirmCardSelection)
        content.addSubview(cardClickButton)

        leftChevron.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: nil)
        rightChevron.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
        for chevron in [leftChevron, rightChevron] {
            chevron.isBordered = false
            chevron.title = ""
            chevron.contentTintColor = .secondaryLabelColor
            chevron.target = self
            content.addSubview(chevron)
        }
        leftChevron.action = #selector(selectPreviousApplication)
        rightChevron.action = #selector(selectNextApplication)

        listViewport.wantsLayer = true
        listViewport.layer?.masksToBounds = true
        content.addSubview(listViewport)
        content.addSubview(listName)
        content.addSubview(listCount)
        content.addSubview(listHint)

        cardName.font = .systemFont(ofSize: 15, weight: .semibold)
        cardName.textColor = .labelColor
        cardCount.font = .systemFont(ofSize: 11, weight: .medium)
        cardCount.textColor = .secondaryLabelColor
        cardHint.font = .systemFont(ofSize: 10, weight: .regular)
        cardHint.textColor = .tertiaryLabelColor
        listName.font = .systemFont(ofSize: 12, weight: .semibold)
        listName.textColor = .labelColor
        listName.alignment = .center
        listCount.font = .systemFont(ofSize: 10, weight: .medium)
        listCount.textColor = .secondaryLabelColor
        listHint.font = .systemFont(ofSize: 9, weight: .regular)
        listHint.textColor = .tertiaryLabelColor
        listHint.alignment = .center

        contentView = content
    }

    private func updateSelection(application: NSRunningApplication, index: Int, count: Int) {
        let name = application.localizedName ?? application.bundleIdentifier ?? localizer.tr("background_picker.unknown_app")
        let position = localizer.tr("background_picker.position", index + 1, count)
        cardIcon.image = application.icon ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)
        cardName.stringValue = name
        cardCount.stringValue = position
        cardHint.stringValue = localizer.tr("background_picker.hint")
        cardClickButton.toolTip = localizer.tr("background_picker.open_selected_app")
        cardClickButton.setAccessibilityLabel(name)
        listName.stringValue = name
        listCount.stringValue = position
        listHint.stringValue = localizer.tr("background_picker.hint")
        rebuildHorizontalList()
    }

    private func rebuildHorizontalList() {
        listViewport.subviews.forEach { $0.removeFromSuperview() }
        guard !currentApplications.isEmpty else { return }

        let itemWidth: CGFloat = 68
        let visibleCount = min(currentApplications.count, 7)
        let viewportWidth = listViewport.bounds.width > 0 ? listViewport.bounds.width : max(0, frame.width - 32)
        let firstOffset = -(visibleCount / 2)
        let leadingInset = viewportWidth / 2 - CGFloat(visibleCount / 2) * itemWidth - itemWidth / 2

        for position in 0..<visibleCount {
            let offset = firstOffset + position
            let appIndex = (currentIndex + offset + currentApplications.count) % currentApplications.count
            let item = BackgroundAppPickerIcon(
                application: currentApplications[appIndex],
                appIndex: appIndex,
                selected: appIndex == currentIndex,
                onClick: { [weak self] index in
                    guard let self else { return }
                    if index == self.currentIndex {
                        self.onConfirmSelection?()
                    } else {
                        self.onSelectApplication?(index)
                    }
                }
            )
            item.frame.origin.x = leadingInset + CGFloat(position) * itemWidth + 2
            listViewport.addSubview(item)
        }
    }

    private func layoutContent() {
        guard let content = contentView else { return }
        let width = content.bounds.width
        let height = content.bounds.height
        glass.frame = content.bounds

        let isList = currentStyle == .horizontalBar
        [cardIcon, cardName, cardCount, cardHint, cardClickButton, leftChevron, rightChevron].forEach { $0.isHidden = isList }
        [listViewport, listName, listCount, listHint].forEach { $0.isHidden = !isList }

        if isList {
            listViewport.frame = NSRect(x: 16, y: 42, width: width - 32, height: 68)
            listName.frame = NSRect(x: 18, y: 22, width: width - 36, height: 16)
            listCount.frame = NSRect(x: width - 54, y: 7, width: 42, height: 12)
            listHint.frame = NSRect(x: 18, y: 6, width: width - 80, height: 14)
            rebuildHorizontalList()
        } else {
            leftChevron.frame = NSRect(x: 24, y: 41, width: 14, height: 22)
            cardIcon.frame = NSRect(x: 54, y: (height - 50) / 2, width: 50, height: 50)
            cardName.frame = NSRect(x: 118, y: 62, width: width - 152, height: 18)
            cardCount.frame = NSRect(x: 118, y: 43, width: width - 152, height: 14)
            cardHint.frame = NSRect(x: 118, y: 24, width: width - 152, height: 14)
            rightChevron.frame = NSRect(x: width - 38, y: 41, width: 14, height: 22)
            cardClickButton.frame = NSRect(x: 48, y: 12, width: width - 96, height: height - 24)
        }
    }

    @objc private func selectPreviousApplication() {
        guard !currentApplications.isEmpty else { return }
        onSelectApplication?((currentIndex - 1 + currentApplications.count) % currentApplications.count)
    }

    @objc private func selectNextApplication() {
        guard !currentApplications.isEmpty else { return }
        onSelectApplication?((currentIndex + 1) % currentApplications.count)
    }

    @objc private func confirmCardSelection() {
        onConfirmSelection?()
    }
}
