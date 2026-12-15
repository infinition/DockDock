import CoreGraphics
import Foundation

public struct MagnifiedItemLayout: Sendable, Equatable {
    public let index: Int
    public let scale: CGFloat
    public let size: CGFloat
    public let centerX: CGFloat

    public init(index: Int, scale: CGFloat, size: CGFloat, centerX: CGFloat) {
        self.index = index
        self.scale = scale
        self.size = size
        self.centerX = centerX
    }
}

public struct DockRowLayout: Sendable, Equatable {
    public let items: [MagnifiedItemLayout]
    public let totalContentWidth: CGFloat
    public let maxItemHeight: CGFloat

    public init(items: [MagnifiedItemLayout], totalContentWidth: CGFloat, maxItemHeight: CGFloat) {
        self.items = items
        self.totalContentWidth = totalContentWidth
        self.maxItemHeight = maxItemHeight
    }
}

public enum MagnificationMath {
    public static func scale(
        distance: CGFloat,
        baseSize: CGFloat,
        maxScale: CGFloat,
        enabled: Bool
    ) -> CGFloat {
        guard enabled, maxScale > 1.0 else { return 1.0 }
        let radius = max(baseSize * 2.4, 96)
        let absDist = abs(distance)
        guard absDist < radius else { return 1.0 }
        let cosineFactor = 0.5 * (1.0 + cos(.pi * absDist / radius))
        return 1.0 + (maxScale - 1.0) * cosineFactor
    }

    /// Computes horizontal positions and scales for a row of dock icons centered around `containerCenterX`.
    /// When `hoverX` is provided, icons near `hoverX` smoothly magnify using a cosine bell curve.
    public static func computeRowLayout(
        itemCount: Int,
        baseSize: CGFloat,
        spacing: CGFloat,
        maxScale: CGFloat,
        magnificationEnabled: Bool,
        hoverX: CGFloat?,
        containerCenterX: CGFloat
    ) -> DockRowLayout {
        guard itemCount > 0 else {
            return DockRowLayout(items: [], totalContentWidth: 0, maxItemHeight: baseSize)
        }

        // Compute resting centers first to evaluate distance cleanly without feedback jitter.
        let restStride = baseSize + spacing
        let restTotalWidth = CGFloat(itemCount) * baseSize + CGFloat(max(0, itemCount - 1)) * spacing
        let restStartX = containerCenterX - restTotalWidth / 2.0

        var scales: [CGFloat] = []
        scales.reserveCapacity(itemCount)
        var sizes: [CGFloat] = []
        sizes.reserveCapacity(itemCount)

        for i in 0..<itemCount {
            let restCenterX = restStartX + CGFloat(i) * restStride + baseSize / 2.0
            let s: CGFloat
            if let hoverX {
                s = scale(
                    distance: hoverX - restCenterX,
                    baseSize: baseSize,
                    maxScale: maxScale,
                    enabled: magnificationEnabled
                )
            } else {
                s = 1.0
            }
            scales.append(s)
            sizes.append(baseSize * s)
        }

        let totalWidth = sizes.reduce(0, +) + CGFloat(max(0, itemCount - 1)) * spacing
        var cursorX = containerCenterX - totalWidth / 2.0
        var layouts: [MagnifiedItemLayout] = []
        layouts.reserveCapacity(itemCount)
        var maxH = baseSize

        for i in 0..<itemCount {
            let sz = sizes[i]
            let cx = cursorX + sz / 2.0
            layouts.append(MagnifiedItemLayout(index: i, scale: scales[i], size: sz, centerX: cx))
            cursorX += sz + spacing
            if sz > maxH {
                maxH = sz
            }
        }

        return DockRowLayout(items: layouts, totalContentWidth: totalWidth, maxItemHeight: maxH)
    }
}
