import AppKit
import Foundation
import QuartzCore

/// Renders a macOS-authentic glass surface:
/// - On macOS 26+, uses the native AppKit `NSGlassEffectView` (Liquid Glass) dynamically so the project
///   still compiles cleanly on macOS 14/15 toolchains.
/// - On macOS 14/15, falls back to a layered `NSVisualEffectView` with top specular sheen and dual hairline rim.
@MainActor
public final class GlassBackdropView: NSView {
    private var nativeGlassView: NSView?
    private var fallbackVisualEffect: NSVisualEffectView?
    private let tintLayer = CALayer()
    private let specularTopLayer = CAGradientLayer()
    private let innerRimLayer = CAGradientLayer()
    private let innerRimMask = CAShapeLayer()
    private let outerHairlineLayer = CALayer()

    public var cornerRadius: CGFloat = 20 {
        didSet {
            updateGeometryAndAppearance()
        }
    }

    public var isNativeLiquidGlassActive: Bool {
        nativeGlassView != nil
    }

    public init(cornerRadius: CGFloat = 20) {
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        setupBackdrop()
        updateGeometryAndAppearance()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupBackdrop() {
        if let glassClass = NSClassFromString("NSGlassEffectView") as? NSView.Type {
            let glass = glassClass.init(frame: bounds)
            glass.autoresizingMask = [.width, .height]
            glass.setValue(Double(cornerRadius), forKey: "cornerRadius")
            glass.setValue(0, forKey: "style") // .regular glass style matching macOS Dock
            addSubview(glass)
            nativeGlassView = glass

            // Subtle specular top-edge sheen + hairline rim to match the native Dock glass contour.
            wantsLayer = true
            setupSpecularOverlays(lightweightForNativeGlass: true)
            return
        }

        // macOS 14 / 15 fallback: multi-layer frosted glass matching Sonoma/Sequoia Dock.
        let vfx = NSVisualEffectView(frame: bounds)
        vfx.autoresizingMask = [.width, .height]
        vfx.material = .hudWindow
        vfx.blendingMode = .behindWindow
        vfx.state = .active
        vfx.wantsLayer = true
        addSubview(vfx)
        fallbackVisualEffect = vfx

        setupSpecularOverlays(lightweightForNativeGlass: false)
    }

    private func setupSpecularOverlays(lightweightForNativeGlass: Bool) {
        // Subtle adaptive glass tint layer
        tintLayer.actions = ["bounds": NSNull(), "position": NSNull(), "cornerRadius": NSNull()]
        layer?.addSublayer(tintLayer)

        // Top specular glass reflection highlight
        specularTopLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        specularTopLayer.endPoint = CGPoint(x: 0.5, y: 0.45)
        specularTopLayer.actions = ["bounds": NSNull(), "position": NSNull(), "cornerRadius": NSNull()]
        layer?.addSublayer(specularTopLayer)

        // Refractive inner border gradient (brighter on top rim, soft on sides, gentle bounce on bottom)
        innerRimLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        innerRimLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        innerRimLayer.mask = innerRimMask
        innerRimLayer.actions = ["bounds": NSNull(), "position": NSNull()]
        innerRimMask.fillColor = NSColor.clear.cgColor
        innerRimMask.strokeColor = NSColor.white.cgColor
        innerRimMask.lineWidth = lightweightForNativeGlass ? 1.0 : 1.25
        layer?.addSublayer(innerRimLayer)

        // Subtle outer dark edge separation hairline
        outerHairlineLayer.borderWidth = 0.5
        outerHairlineLayer.actions = ["bounds": NSNull(), "position": NSNull(), "cornerRadius": NSNull()]
        layer?.addSublayer(outerHairlineLayer)
    }

    public override func layout() {
        super.layout()
        updateGeometryAndAppearance()
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateGeometryAndAppearance()
    }

    private func updateGeometryAndAppearance() {
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let clampedRadius = min(cornerRadius, min(bounds.width, bounds.height) / 2.0)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        layer?.cornerRadius = clampedRadius

        if let glass = nativeGlassView {
            glass.frame = bounds
            glass.setValue(Double(clampedRadius), forKey: "cornerRadius")
            // Keep tint subtle/clear so the native Liquid Glass matches the macOS Dock directly.
            let tint = isDark
                ? NSColor.white.withAlphaComponent(0.04)
                : NSColor.white.withAlphaComponent(0.14)
            glass.setValue(tint, forKey: "tintColor")

            tintLayer.isHidden = true
            specularTopLayer.frame = bounds
            specularTopLayer.cornerRadius = clampedRadius
            specularTopLayer.colors = [
                NSColor.white.withAlphaComponent(isDark ? 0.14 : 0.28).cgColor,
                NSColor.white.withAlphaComponent(0.0).cgColor
            ]
            innerRimLayer.frame = bounds
            innerRimLayer.colors = [
                NSColor.white.withAlphaComponent(isDark ? 0.34 : 0.60).cgColor,
                NSColor.white.withAlphaComponent(isDark ? 0.10 : 0.20).cgColor,
                NSColor.white.withAlphaComponent(isDark ? 0.18 : 0.34).cgColor
            ]
            outerHairlineLayer.frame = bounds
            outerHairlineLayer.cornerRadius = clampedRadius
            outerHairlineLayer.borderColor = NSColor.black.withAlphaComponent(isDark ? 0.24 : 0.12).cgColor
        } else {
            fallbackVisualEffect?.frame = bounds
            fallbackVisualEffect?.material = isDark ? .hudWindow : .popover
            fallbackVisualEffect?.layer?.cornerRadius = clampedRadius

            tintLayer.isHidden = false
            tintLayer.frame = bounds
            tintLayer.cornerRadius = clampedRadius
            tintLayer.backgroundColor = isDark
                ? NSColor(white: 0.16, alpha: 0.24).cgColor
                : NSColor(white: 0.96, alpha: 0.32).cgColor

            specularTopLayer.frame = bounds
            specularTopLayer.cornerRadius = clampedRadius
            specularTopLayer.colors = [
                NSColor.white.withAlphaComponent(isDark ? 0.22 : 0.42).cgColor,
                NSColor.white.withAlphaComponent(isDark ? 0.03 : 0.06).cgColor,
                NSColor.white.withAlphaComponent(0.0).cgColor
            ]

            innerRimLayer.frame = bounds
            innerRimLayer.colors = [
                NSColor.white.withAlphaComponent(isDark ? 0.44 : 0.72).cgColor,
                NSColor.white.withAlphaComponent(isDark ? 0.16 : 0.28).cgColor,
                NSColor.white.withAlphaComponent(isDark ? 0.24 : 0.42).cgColor
            ]

            outerHairlineLayer.frame = bounds
            outerHairlineLayer.cornerRadius = clampedRadius
            outerHairlineLayer.borderColor = NSColor.black.withAlphaComponent(isDark ? 0.32 : 0.15).cgColor
        }

        let insetBounds = bounds.insetBy(dx: 0.75, dy: 0.75)
        if insetBounds.width > 0 && insetBounds.height > 0 {
            let rimRadius = max(0, clampedRadius - 0.75)
            innerRimMask.path = CGPath(
                roundedRect: insetBounds,
                cornerWidth: rimRadius,
                cornerHeight: rimRadius,
                transform: nil
            )
        }

        CATransaction.commit()
    }
}
