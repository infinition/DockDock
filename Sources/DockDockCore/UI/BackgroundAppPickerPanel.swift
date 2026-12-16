import AppKit
import Foundation

@MainActor
public final class BackgroundAppPickerPanel: NSPanel {
    private let glass = GlassBackdropView(cornerRadius: 24, glassClarity: 0.92)
    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "")
    private let localizer: Localizer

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

    public func show(application: NSRunningApplication, index: Int, count: Int, on screen: NSScreen, gap: CGFloat, clarity: CGFloat) {
        glass.glassClarity = clarity
        iconView.image = application.icon ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)
        nameLabel.stringValue = application.localizedName ?? application.bundleIdentifier ?? localizer.tr("background_picker.unknown_app")
        countLabel.stringValue = localizer.tr("background_picker.position", index + 1, count)
        hintLabel.stringValue = localizer.tr("background_picker.hint")
        let metrics = NativeDockGeometry.metrics(for: screen)
        let frame = CGRect(
            x: round(screen.frame.midX - 215),
            y: round(metrics.dockTopY + gap + 10),
            width: 430,
            height: 104
        )
        setFrame(frame, display: true)
        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            self.animator().alphaValue = 1
        }
    }

    public func update(application: NSRunningApplication, index: Int, count: Int) {
        iconView.image = application.icon ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)
        nameLabel.stringValue = application.localizedName ?? application.bundleIdentifier ?? localizer.tr("background_picker.unknown_app")
        countLabel.stringValue = localizer.tr("background_picker.position", index + 1, count)
    }

    public func dismissPicker() {
        orderOut(nil)
    }

    private func buildContent() {
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 430, height: 104))
        content.wantsLayer = true
        content.layer?.masksToBounds = false
        glass.frame = content.bounds
        glass.autoresizingMask = [.width, .height]
        content.addSubview(glass)

        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 14
        row.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(row)

        let left = symbolView("chevron.left")
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setContentHuggingPriority(.required, for: .vertical)
        let right = symbolView("chevron.right")
        row.addArrangedSubview(left)
        row.addArrangedSubview(iconView)

        let labels = NSStackView(views: [nameLabel, countLabel, hintLabel])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 3
        row.addArrangedSubview(labels)
        row.addArrangedSubview(right)

        nameLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        nameLabel.textColor = .labelColor
        countLabel.font = .systemFont(ofSize: 11, weight: .medium)
        countLabel.textColor = .secondaryLabelColor
        hintLabel.font = .systemFont(ofSize: 10, weight: .regular)
        hintLabel.textColor = .tertiaryLabelColor

        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 50),
            iconView.heightAnchor.constraint(equalToConstant: 50),
            left.widthAnchor.constraint(equalToConstant: 14),
            right.widthAnchor.constraint(equalToConstant: 14),
            row.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 28),
            row.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -28),
            row.centerYAnchor.constraint(equalTo: content.centerYAnchor)
        ])
        contentView = content
    }

    private func symbolView(_ name: String) -> NSImageView {
        let view = NSImageView()
        view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        view.contentTintColor = .secondaryLabelColor
        view.imageScaling = .scaleProportionallyDown
        return view
    }
}
