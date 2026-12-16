import AppKit
import Foundation
import QuartzCore

/// Renders a macOS-authentic glass surface:
/// - On macOS 26+, uses Apple's native `NSGlassEffectView` directly (Clear Liquid Glass by default,
///   with smooth clarity control and macOS 27 interactive glass support) with zero muddy overlays.
/// - On macOS 14/15, falls back to a layered `NSVisualEffectView` with specular sheen and dual hairline rim.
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

    /// Glass clarity from 0.0 (frosted/tinted) to 1.0 (pure ultra-clear Apple Liquid Glass).
    public var glassClarity: CGFloat = 0.90 {
        didSet {
            let clamped = min(max(glassClarity, 0.0), 1.0)
            if clamped != glassClarity {
                glassClarity = clamped
                return
            }
            updateGeometryAndAppearance()
        }
    }

    public var isNativeLiquidGlassActive: Bool {
        nativeGlassView != nil
    }

    public init(cornerRadius: CGFloat = 20, glassClarity: CGFloat = 0.90) {
        self.cornerRadius = cornerRadius
        self.glassClarity = min(max(glassClarity, 0.0), 1.0)
        super.init(frame: .zero)
        wantsLayer = true
        setupBackdrop()
        updateGeometryAndAppearance()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupBackdrop() {
        if let glassClass = NSClassFromString("NSGlassEffectView") as? NSView.Type {
            // Do NOT mask bounds so NSGlassEffectView's native optical rim and elevation halo render intact.
            layer?.masksToBounds = false
            let glass = glassClass.init(frame: bounds)
            glass.autoresizingMask = [.width, .height]
            glass.setValue(Double(cornerRadius), forKey: "cornerRadius")
            glass.setValue(1, forKey: "style") // NSGlassEffectViewStyleClear
            if glass.responds(to: NSSelectorFromString("setEffectIsInteractive:")) {
                glass.setValue(true, forKey: "effectIsInteractive")
            }
            addSubview(glass)
            nativeGlassView = glass
            return
        }

        // macOS 14 / 15 fallback: multi-layer frosted glass matching Sonoma/Sequoia Dock.
        layer?.masksToBounds = true
        let vfx = NSVisualEffectView(frame: bounds)
        vfx.autoresizingMask = [.width, .height]
        vfx.material = .hudWindow
        vfx.blendingMode = .behindWindow
        vfx.state = .active
        vfx.wantsLayer = true
        addSubview(vfx)
        fallbackVisualEffect = vfx

        setupFallbackOverlays()
    }

    private func setupFallbackOverlays() {
        tintLayer.actions = ["bounds": NSNull(), "position": NSNull(), "cornerRadius": NSNull()]
        layer?.addSublayer(tintLayer)

        specularTopLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        specularTopLayer.endPoint = CGPoint(x: 0.5, y: 0.45)
        specularTopLayer.actions = ["bounds": NSNull(), "position": NSNull(), "cornerRadius": NSNull()]
        layer?.addSublayer(specularTopLayer)

        innerRimLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        innerRimLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        innerRimLayer.mask = innerRimMask
        innerRimLayer.actions = ["bounds": NSNull(), "position": NSNull()]
        innerRimMask.fillColor = NSColor.clear.cgColor
        innerRimMask.strokeColor = NSColor.white.cgColor
        innerRimMask.lineWidth = 1.25
        layer?.addSublayer(innerRimLayer)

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

        if let glass = nativeGlassView {
            glass.frame = bounds
            glass.setValue(Double(clampedRadius), forKey: "cornerRadius")

            // Clarity >= 0.45 uses Clear Liquid Glass (style = 1, matching macOS Dock optical transparency).
            // Clarity < 0.45 switches to Regular frosted Liquid Glass (style = 0) with progressive tint.
            if glassClarity >= 0.45 {
                glass.setValue(1, forKey: "style") // NSGlassEffectViewStyleClear
                // At 0.90..1.00 clarity, keep tintColor nil for 100% pure Apple Clear Liquid Glass.
                let normalizedTint = max(0.0, (0.90 - glassClarity) / 0.45)
                if normalizedTint <= 0.01 {
                    glass.setValue(nil, forKey: "tintColor")
                } else {
                    let tintAlpha = normalizedTint * (isDark ? 0.20 : 0.28)
                    let tint = isDark
                        ? NSColor(white: 0.14, alpha: tintAlpha)
                        : NSColor(white: 0.96, alpha: tintAlpha)
                    glass.setValue(tint, forKey: "tintColor")
                }
            } else {
                glass.setValue(0, forKey: "style") // NSGlassEffectViewStyleRegular
                let normalizedFrost = max(0.0, (0.45 - glassClarity) / 0.45)
                let tintAlpha = normalizedFrost * (isDark ? 0.34 : 0.42)
                if tintAlpha <= 0.01 {
                    glass.setValue(nil, forKey: "tintColor")
                } else {
                    let tint = isDark
                        ? NSColor(white: 0.10, alpha: tintAlpha)
                        : NSColor(white: 0.97, alpha: tintAlpha)
                    glass.setValue(tint, forKey: "tintColor")
                }
            }

            CATransaction.commit()
            return
        }

        // macOS 14/15 fallback rendering scaled by glassClarity.
        layer?.cornerRadius = clampedRadius
        fallbackVisualEffect?.frame = bounds
        fallbackVisualEffect?.material = isDark ? .hudWindow : .popover
        fallbackVisualEffect?.layer?.cornerRadius = clampedRadius

        let frostFactor = 1.0 - glassClarity
        tintLayer.frame = bounds
        tintLayer.cornerRadius = clampedRadius
        tintLayer.backgroundColor = isDark
            ? NSColor(white: 0.12, alpha: 0.06 + frostFactor * 0.34).cgColor
            : NSColor(white: 0.97, alpha: 0.10 + frostFactor * 0.42).cgColor

        specularTopLayer.frame = bounds
        specularTopLayer.cornerRadius = clampedRadius
        specularTopLayer.colors = [
            NSColor.white.withAlphaComponent(isDark ? 0.24 : 0.45).cgColor,
            NSColor.white.withAlphaComponent(isDark ? 0.03 : 0.06).cgColor,
            NSColor.white.withAlphaComponent(0.0).cgColor
        ]

        innerRimLayer.frame = bounds
        innerRimLayer.colors = [
            NSColor.white.withAlphaComponent(isDark ? 0.48 : 0.76).cgColor,
            NSColor.white.withAlphaComponent(isDark ? 0.18 : 0.30).cgColor,
            NSColor.white.withAlphaComponent(isDark ? 0.26 : 0.44).cgColor
        ]

        outerHairlineLayer.frame = bounds
        outerHairlineLayer.cornerRadius = clampedRadius
        outerHairlineLayer.borderColor = NSColor.black.withAlphaComponent(isDark ? 0.30 : 0.14).cgColor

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
