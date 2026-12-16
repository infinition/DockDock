import AppKit
import Foundation

@MainActor
private final class BackgroundAppPickerIcon: NSView {
    private let backplate = NSView()
    private let iconView = NSImageView()

    init(application: NSRunningApplication, selected: Bool) {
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
        iconView.toolTip = application.localizedName ?? application.bundleIdentifier
        iconView.setAccessibilityLabel(application.localizedName ?? application.bundleIdentifier ?? "App")
        addSubview(iconView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

@MainActor
public final class BackgroundAppPickerPanel: NSPanel {
    private let glass = GlassBackdropView(cornerRadius: 24, glassClarity: 0.92)
    private let cardIcon = NSImageView()
    private let cardName = NSTextField(labelWithString: "")
    private let cardCount = NSTextField(labelWithString: "")
    private let cardHint = NSTextField(labelWithString: "")
    private let leftChevron = NSImageView()
    private let rightChevron = NSImageView()
    private let listScrollView = NSScrollView()
    private let listDocumentView = NSView()
    private let listName = NSTextField(labelWithString: "")
    private let listCount = NSTextField(labelWithString: "")
    private let listHint = NSTextField(labelWithString: "")
    private let localizer: Localizer

    private var currentStyle: BackgroundAppPickerStyle = .focusedCard
    private var currentApplications: [NSRunningApplication] = []
    private var currentIndex = 0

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
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true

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

    public func dismissPicker() {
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

        leftChevron.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: nil)
        rightChevron.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
        for chevron in [leftChevron, rightChevron] {
            chevron.contentTintColor = .secondaryLabelColor
            chevron.imageScaling = .scaleProportionallyDown
            content.addSubview(chevron)
        }

        listScrollView.drawsBackground = false
        listScrollView.borderType = .noBorder
        listScrollView.hasHorizontalScroller = false
        listScrollView.hasVerticalScroller = false
        listScrollView.documentView = listDocumentView
        content.addSubview(listScrollView)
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
        listName.stringValue = name
        listCount.stringValue = position
        listHint.stringValue = localizer.tr("background_picker.hint")
        rebuildHorizontalList()
    }

    private func rebuildHorizontalList() {
        listDocumentView.subviews.forEach { $0.removeFromSuperview() }
        let itemWidth: CGFloat = 68
        listDocumentView.frame = NSRect(x: 0, y: 0, width: CGFloat(currentApplications.count) * itemWidth, height: 66)
        for (index, app) in currentApplications.enumerated() {
            let item = BackgroundAppPickerIcon(application: app, selected: index == currentIndex)
            item.frame.origin.x = CGFloat(index) * itemWidth + 2
            listDocumentView.addSubview(item)
        }
    }

    private func layoutContent() {
        guard let content = contentView else { return }
        let width = content.bounds.width
        let height = content.bounds.height
        glass.frame = content.bounds

        let isList = currentStyle == .horizontalBar
        [cardIcon, cardName, cardCount, cardHint, leftChevron, rightChevron].forEach { $0.isHidden = isList }
        [listScrollView, listName, listCount, listHint].forEach { $0.isHidden = !isList }

        if isList {
            listScrollView.frame = NSRect(x: 16, y: 42, width: width - 32, height: 68)
            listName.frame = NSRect(x: 18, y: 22, width: width - 36, height: 16)
            listCount.frame = NSRect(x: width - 54, y: 7, width: 42, height: 12)
            listHint.frame = NSRect(x: 18, y: 6, width: width - 80, height: 14)
            let itemWidth: CGFloat = 68
            let stripWidth = CGFloat(currentApplications.count) * itemWidth
            let viewportWidth = listScrollView.contentSize.width
            let documentWidth = max(stripWidth, viewportWidth)
            let leadingInset = max(0, (documentWidth - stripWidth) / 2)
            listDocumentView.frame = NSRect(x: 0, y: 0, width: documentWidth, height: 66)
            for (index, item) in listDocumentView.subviews.enumerated() {
                item.frame.origin.x = leadingInset + CGFloat(index) * itemWidth + 2
            }
            let maxOrigin = max(0, listDocumentView.frame.width - listScrollView.contentSize.width)
            let selectedMidX = leadingInset + CGFloat(currentIndex) * itemWidth + 34
            let targetX = min(max(0, selectedMidX - listScrollView.contentSize.width / 2), maxOrigin)
            listScrollView.contentView.scroll(to: NSPoint(x: targetX, y: 0))
            listScrollView.reflectScrolledClipView(listScrollView.contentView)
        } else {
            leftChevron.frame = NSRect(x: 24, y: 41, width: 14, height: 22)
            cardIcon.frame = NSRect(x: 54, y: (height - 50) / 2, width: 50, height: 50)
            cardName.frame = NSRect(x: 118, y: 62, width: width - 152, height: 18)
            cardCount.frame = NSRect(x: 118, y: 43, width: width - 152, height: 14)
            cardHint.frame = NSRect(x: 118, y: 24, width: width - 152, height: 14)
            rightChevron.frame = NSRect(x: width - 38, y: 41, width: 14, height: 22)
        }
    }
}
