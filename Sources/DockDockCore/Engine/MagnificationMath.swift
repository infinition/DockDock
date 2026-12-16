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
        enabled: Bool,
        radiusMultiplier: CGFloat = 1.85
    ) -> CGFloat {
        guard enabled, maxScale > 1.0 else { return 1.0 }
        let radius = max(baseSize * radiusMultiplier, 84)
        let absDist = abs(distance)
        guard absDist < radius else { return 1.0 }
        let cosineFactor = 0.5 * (1.0 + cos(.pi * absDist / radius))
        // Smooth cubic shaping for a gentle, organic macOS-like falloff.
        let shaped = cosineFactor * cosineFactor * (3.0 - 2.0 * cosineFactor)
        return 1.0 + (maxScale - 1.0) * shaped
    }

    /// Computes fixed-slot centers and target scales so the dock glass pill never changes size during hover.
    public static func computeFixedSlotLayout(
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

        let restStride = baseSize + spacing
        let restTotalWidth = CGFloat(itemCount) * baseSize + CGFloat(max(0, itemCount - 1)) * spacing
        let restStartX = containerCenterX - restTotalWidth / 2.0

        var layouts: [MagnifiedItemLayout] = []
        layouts.reserveCapacity(itemCount)
        var maxH = baseSize

        for i in 0..<itemCount {
            let cx = restStartX + CGFloat(i) * restStride + baseSize / 2.0
            let s: CGFloat
            if let hoverX {
                s = scale(
                    distance: hoverX - cx,
                    baseSize: baseSize,
                    maxScale: maxScale,
                    enabled: magnificationEnabled
                )
            } else {
                s = 1.0
            }
            let sz = baseSize * s
            layouts.append(MagnifiedItemLayout(index: i, scale: s, size: sz, centerX: cx))
            if sz > maxH {
                maxH = sz
            }
        }

        return DockRowLayout(items: layouts, totalContentWidth: restTotalWidth, maxItemHeight: maxH)
    }

    /// Computes a macOS-style elastic wave where icons push apart around the hovered icon while
    /// keeping the total bar width and outer bounds strictly constant (zero pill resizing).
    public static func computeFixedWidthWaveLayout(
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

        let restTotalWidth = CGFloat(itemCount) * baseSize + CGFloat(max(0, itemCount - 1)) * spacing
        let restFirstCenter = containerCenterX - restTotalWidth / 2.0 + baseSize / 2.0
        let restLastCenter = containerCenterX + restTotalWidth / 2.0 - baseSize / 2.0
        let restSpan = restLastCenter - restFirstCenter

        let rawWave = computeRowLayout(
            itemCount: itemCount,
            baseSize: baseSize,
            spacing: spacing,
            maxScale: maxScale,
            magnificationEnabled: magnificationEnabled,
            hoverX: hoverX,
            containerCenterX: containerCenterX
        )

        if itemCount == 1 {
            let only = rawWave.items[0]
            let centered = MagnifiedItemLayout(index: 0, scale: only.scale, size: only.size, centerX: containerCenterX)
            return DockRowLayout(items: [centered], totalContentWidth: restTotalWidth, maxItemHeight: only.size)
        }

        let waveFirstCenter = rawWave.items.first!.centerX
        let waveLastCenter = rawWave.items.last!.centerX
        let waveSpan = max(1.0, waveLastCenter - waveFirstCenter)

        var mapped: [MagnifiedItemLayout] = []
        mapped.reserveCapacity(itemCount)
        for item in rawWave.items {
            let t = (item.centerX - waveFirstCenter) / waveSpan
            let cx = restFirstCenter + t * restSpan
            mapped.append(MagnifiedItemLayout(index: item.index, scale: item.scale, size: item.size, centerX: cx))
        }

        return DockRowLayout(items: mapped, totalContentWidth: restTotalWidth, maxItemHeight: rawWave.maxItemHeight)
    }

    /// Expanding layout helper (kept for compatibility and comparison).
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
