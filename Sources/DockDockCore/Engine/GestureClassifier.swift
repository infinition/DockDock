import Foundation

public struct ScrollSample: Sendable, Equatable {
    public let deltaX: Double
    public let deltaY: Double
    public let isDirectionInverted: Bool
    public let hasPreciseDeltas: Bool
    public let isMomentum: Bool
    public let isGestureEnded: Bool
    public let timestamp: TimeInterval

    public init(
        deltaX: Double,
        deltaY: Double,
        isDirectionInverted: Bool,
        hasPreciseDeltas: Bool,
        isMomentum: Bool,
        isGestureEnded: Bool,
        timestamp: TimeInterval
    ) {
        self.deltaX = deltaX
        self.deltaY = deltaY
        self.isDirectionInverted = isDirectionInverted
        self.hasPreciseDeltas = hasPreciseDeltas
        self.isMomentum = isMomentum
        self.isGestureEnded = isGestureEnded
        self.timestamp = timestamp
    }
}

public enum GestureAction: Sendable, Equatable {
    case reveal
    case hide
    case switchDrawer(delta: Int)
}

public struct GestureThresholds: Sendable, Equatable {
    public var verticalThreshold: Double
    public var horizontalThreshold: Double
    public var naturalHorizontalSwipe: Bool
    public var invertVerticalReveal: Bool

    public init(
        verticalThreshold: Double = 16,
        horizontalThreshold: Double = 34,
        naturalHorizontalSwipe: Bool = true,
        invertVerticalReveal: Bool = false
    ) {
        self.verticalThreshold = verticalThreshold
        self.horizontalThreshold = horizontalThreshold
        self.naturalHorizontalSwipe = naturalHorizontalSwipe
        self.invertVerticalReveal = invertVerticalReveal
    }
}

/// Pure state machine converting scroll samples into DockDock reveal, hide, and drawer switch actions.
public final class GestureClassifier {
    private var accumulatedVertical: Double = 0
    private var accumulatedHorizontal: Double = 0
    private var lastSampleTime: TimeInterval = 0
    private var verticalCooldownUntil: TimeInterval = 0
    private var horizontalCooldownUntil: TimeInterval = 0
    private var horizontalLockedUntilGestureEnd = false
    private var verticalLockedUntilGestureEnd = false

    private let idleResetInterval: TimeInterval = 0.28
    private let verticalCooldown: TimeInterval = 0.35
    private let horizontalCooldown: TimeInterval = 0.30

    public init() {}

    public func reset() {
        accumulatedVertical = 0
        accumulatedHorizontal = 0
        horizontalLockedUntilGestureEnd = false
        verticalLockedUntilGestureEnd = false
    }

    public func process(
        sample: ScrollSample,
        thresholds: GestureThresholds,
        isDockVisible: Bool,
        isOverNativeDock: Bool,
        isOverCustomDock: Bool
    ) -> GestureAction? {
        // Ignore inertial momentum tail so a single swipe never double-triggers.
        if sample.isMomentum {
            return nil
        }

        if sample.isGestureEnded {
            reset()
            return nil
        }

        // Reset accumulators after a brief pause between distinct gestures or wheel notches.
        if sample.timestamp - lastSampleTime > idleResetInterval {
            accumulatedVertical = 0
            accumulatedHorizontal = 0
            horizontalLockedUntilGestureEnd = false
            verticalLockedUntilGestureEnd = false
        }
        lastSampleTime = sample.timestamp

        // Normalize discrete mouse wheel clicks (typically 1..3 units per notch) to points.
        let scale: Double = sample.hasPreciseDeltas ? 1.0 : 12.0
        let dx = sample.deltaX * scale
        let dy = sample.deltaY * scale

        // Physical upward finger/wheel motion:
        // With Natural Scrolling ON, moving fingers UP produces negative scrollingDeltaY.
        // With Natural Scrolling OFF, rolling wheel / moving fingers UP produces positive scrollingDeltaY.
        var physicalUp = sample.isDirectionInverted ? -dy : dy
        if thresholds.invertVerticalReveal {
            physicalUp = -physicalUp
        }

        // Horizontal swipe direction:
        // With Natural Scrolling ON, swiping fingers LEFT produces negative scrollingDeltaX,
        // which naturally brings the NEXT drawer (+1) in from the right.
        var horizontalStepSignal = -dx
        if !sample.isDirectionInverted {
            horizontalStepSignal = dx
        }
        if !thresholds.naturalHorizontalSwipe {
            horizontalStepSignal = -horizontalStepSignal
        }

        let absX = abs(dx)
        let absY = abs(dy)

        // When hidden: only upward vertical scroll over the native Dock triggers reveal.
        if !isDockVisible {
            guard isOverNativeDock else {
                accumulatedVertical = 0
                return nil
            }
            guard absY >= absX else { return nil }
            guard sample.timestamp >= verticalCooldownUntil, !verticalLockedUntilGestureEnd else { return nil }

            if physicalUp > 0 {
                accumulatedVertical += physicalUp
            } else {
                accumulatedVertical = 0
            }

            if accumulatedVertical >= thresholds.verticalThreshold {
                accumulatedVertical = 0
                verticalCooldownUntil = sample.timestamp + verticalCooldown
                verticalLockedUntilGestureEnd = sample.hasPreciseDeltas
                return .reveal
            }
            return nil
        }

        // When visible:
        // 1. Horizontal swipe over custom dock (or native dock) switches drawers.
        if (isOverCustomDock || isOverNativeDock), absX > absY * 1.15 {
            guard sample.timestamp >= horizontalCooldownUntil, !horizontalLockedUntilGestureEnd else { return nil }

            // Reset accumulator if user reversed swipe direction mid-gesture.
            if (accumulatedHorizontal > 0 && horizontalStepSignal < 0)
                || (accumulatedHorizontal < 0 && horizontalStepSignal > 0) {
                accumulatedHorizontal = 0
            }
            accumulatedHorizontal += horizontalStepSignal

            if abs(accumulatedHorizontal) >= thresholds.horizontalThreshold {
                let step = accumulatedHorizontal > 0 ? 1 : -1
                accumulatedHorizontal = 0
                horizontalCooldownUntil = sample.timestamp + horizontalCooldown
                horizontalLockedUntilGestureEnd = sample.hasPreciseDeltas
                return .switchDrawer(delta: step)
            }
            return nil
        }

        // 2. Downward vertical scroll over custom dock or native dock hides DockDock.
        if (isOverCustomDock || isOverNativeDock), absY >= absX {
            guard sample.timestamp >= verticalCooldownUntil, !verticalLockedUntilGestureEnd else { return nil }

            if physicalUp < 0 {
                accumulatedVertical += (-physicalUp)
            } else {
                accumulatedVertical = 0
            }

            if accumulatedVertical >= thresholds.verticalThreshold {
                accumulatedVertical = 0
                verticalCooldownUntil = sample.timestamp + verticalCooldown
                verticalLockedUntilGestureEnd = sample.hasPreciseDeltas
                return .hide
            }
        }

        return nil
    }
}
