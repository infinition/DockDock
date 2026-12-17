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
    case showDesktop
    case fillActiveWindow
    case switchDrawer(delta: Int)
    case selectBackgroundApp(delta: Int)
    case confirmBackgroundApp
}

public struct GestureThresholds: Sendable, Equatable {
    public var verticalThreshold: Double
    public var horizontalThreshold: Double
    public var backgroundAppPickerHorizontalThreshold: Double
    public var naturalHorizontalSwipe: Bool
    public var invertVerticalReveal: Bool
    public var scrollDownToShowDesktop: Bool
    public var scrollUpAgainToFillWindow: Bool
    public var confirmBackgroundAppOnSwipeDown: Bool
    public var backgroundAppPickerActive: Bool

    public init(
        verticalThreshold: Double = 16,
        horizontalThreshold: Double = 34,
        backgroundAppPickerHorizontalThreshold: Double = 34,
        naturalHorizontalSwipe: Bool = true,
        invertVerticalReveal: Bool = false,
        scrollDownToShowDesktop: Bool = true,
        scrollUpAgainToFillWindow: Bool = true,
        confirmBackgroundAppOnSwipeDown: Bool = true,
        backgroundAppPickerActive: Bool = false
    ) {
        self.verticalThreshold = verticalThreshold
        self.horizontalThreshold = horizontalThreshold
        self.backgroundAppPickerHorizontalThreshold = backgroundAppPickerHorizontalThreshold
        self.naturalHorizontalSwipe = naturalHorizontalSwipe
        self.invertVerticalReveal = invertVerticalReveal
        self.scrollDownToShowDesktop = scrollDownToShowDesktop
        self.scrollUpAgainToFillWindow = scrollUpAgainToFillWindow
        self.confirmBackgroundAppOnSwipeDown = confirmBackgroundAppOnSwipeDown
        self.backgroundAppPickerActive = backgroundAppPickerActive
    }
}

/// Pure state machine converting scroll samples into DockDock reveal, hide, show-desktop, and drawer switch actions.
public final class GestureClassifier {
    private var accumulatedUp: Double = 0
    private var accumulatedDown: Double = 0
    private var accumulatedHorizontal: Double = 0
    private var lastSampleTime: TimeInterval = 0
    private var verticalCooldownUntil: TimeInterval = 0
    private var horizontalCooldownUntil: TimeInterval = 0
    private var horizontalLockedUntilGestureEnd = false
    private var verticalLockedUntilGestureEnd = false

    private let idleResetInterval: TimeInterval = 0.28
    private let verticalCooldown: TimeInterval = 0.35
    private let desktopCooldown: TimeInterval = 0.45
    private let horizontalCooldown: TimeInterval = 0.30

    public init() {}

    public func reset() {
        accumulatedUp = 0
        accumulatedDown = 0
        accumulatedHorizontal = 0
        horizontalLockedUntilGestureEnd = false
        verticalLockedUntilGestureEnd = false
    }

    /// Clears partial scroll accumulators without releasing an active gesture lock or cooldown.
    /// Prevents a downward swipe that hides DockDock from chaining into Show Desktop on the same swipe.
    public func clearAccumulatorsPreservingLocks() {
        accumulatedUp = 0
        accumulatedDown = 0
        accumulatedHorizontal = 0
    }

    public func process(
        sample: ScrollSample,
        thresholds: GestureThresholds,
        isDockVisible: Bool,
        isOverNativeDock: Bool,
        isOverCustomDock: Bool
    ) -> GestureAction? {
        if sample.isMomentum && !thresholds.backgroundAppPickerActive {
            return nil
        }

        if sample.isGestureEnded {
            reset()
            return nil
        }

        if sample.timestamp - lastSampleTime > idleResetInterval {
            accumulatedUp = 0
            accumulatedDown = 0
            accumulatedHorizontal = 0
            horizontalLockedUntilGestureEnd = false
            verticalLockedUntilGestureEnd = false
        }
        lastSampleTime = sample.timestamp

        let scale: Double = sample.hasPreciseDeltas ? 1.0 : 12.0
        let dx = sample.deltaX * scale
        let dy = sample.deltaY * scale

        var physicalUp = sample.isDirectionInverted ? -dy : dy
        if thresholds.invertVerticalReveal {
            physicalUp = -physicalUp
        }

        var horizontalStepSignal = -dx
        if !sample.isDirectionInverted {
            horizontalStepSignal = dx
        }
        if !thresholds.naturalHorizontalSwipe {
            horizontalStepSignal = -horizontalStepSignal
        }

        let absX = abs(dx)
        let absY = abs(dy)

        // When hidden:
        // - Upward vertical scroll over the native Dock reveals DockDock.
        // - Downward vertical scroll over the native Dock (if enabled) hides all open apps to show Desktop.
        if !isDockVisible {
            guard isOverNativeDock else {
                accumulatedUp = 0
                accumulatedDown = 0
                return nil
            }

            if thresholds.backgroundAppPickerActive {
                if absX > absY * 1.15 {
                    accumulatedHorizontal -= horizontalStepSignal
                    let threshold = max(1, thresholds.backgroundAppPickerHorizontalThreshold)
                    if abs(accumulatedHorizontal) >= threshold {
                        let direction = accumulatedHorizontal > 0 ? 1.0 : -1.0
                        accumulatedHorizontal -= direction * threshold
                        return .selectBackgroundApp(delta: Int(direction))
                    }
                    return nil
                }

                if sample.isMomentum { return nil }
                guard absY >= absX else { return nil }
                guard sample.timestamp >= verticalCooldownUntil, !verticalLockedUntilGestureEnd else { return nil }
                if physicalUp > 0 {
                    accumulatedDown = 0
                    accumulatedUp += physicalUp
                    let confirmationThreshold = max(40, thresholds.verticalThreshold)
                    if accumulatedUp >= confirmationThreshold {
                        accumulatedUp = 0
                        verticalCooldownUntil = sample.timestamp + desktopCooldown
                        verticalLockedUntilGestureEnd = sample.hasPreciseDeltas
                        return .confirmBackgroundApp
                    }
                } else if physicalUp < 0, thresholds.confirmBackgroundAppOnSwipeDown {
                    accumulatedUp = 0
                    accumulatedDown += -physicalUp
                    let confirmationThreshold = max(40, thresholds.verticalThreshold)
                    if accumulatedDown >= confirmationThreshold {
                        accumulatedDown = 0
                        verticalCooldownUntil = sample.timestamp + desktopCooldown
                        verticalLockedUntilGestureEnd = sample.hasPreciseDeltas
                        return .confirmBackgroundApp
                    }
                } else {
                    accumulatedUp = 0
                    accumulatedDown = 0
                }
                return nil
            }

            guard absY >= absX else { return nil }
            guard sample.timestamp >= verticalCooldownUntil, !verticalLockedUntilGestureEnd else { return nil }

            if physicalUp > 0 {
                accumulatedDown = 0
                accumulatedUp += physicalUp
                if accumulatedUp >= thresholds.verticalThreshold {
                    accumulatedUp = 0
                    verticalCooldownUntil = sample.timestamp + verticalCooldown
                    verticalLockedUntilGestureEnd = sample.hasPreciseDeltas
                    return .reveal
                }
            } else if physicalUp < 0, thresholds.scrollDownToShowDesktop {
                accumulatedUp = 0
                accumulatedDown += (-physicalUp)
                if accumulatedDown >= thresholds.verticalThreshold {
                    accumulatedDown = 0
                    verticalCooldownUntil = sample.timestamp + desktopCooldown
                    verticalLockedUntilGestureEnd = sample.hasPreciseDeltas
                    return .showDesktop
                }
            } else {
                accumulatedUp = 0
                accumulatedDown = 0
            }
            return nil
        }

        // When visible:
        // 1. Horizontal swipe over custom dock (or native dock) switches drawers.
        if (isOverCustomDock || isOverNativeDock), absX > absY * 1.15 {
            guard sample.timestamp >= horizontalCooldownUntil, !horizontalLockedUntilGestureEnd else { return nil }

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

        // 2. Vertical scroll while visible:
        // - Downward hides DockDock.
        // - Upward again (when enabled) fills/maximizes the active window (like Fn+Ctrl+F).
        if (isOverCustomDock || isOverNativeDock), absY >= absX {
            guard sample.timestamp >= verticalCooldownUntil, !verticalLockedUntilGestureEnd else { return nil }

            if physicalUp < 0 {
                accumulatedUp = 0
                accumulatedDown += (-physicalUp)
                if accumulatedDown >= thresholds.verticalThreshold {
                    accumulatedDown = 0
                    verticalCooldownUntil = sample.timestamp + verticalCooldown
                    verticalLockedUntilGestureEnd = sample.hasPreciseDeltas
                    return .hide
                }
            } else if physicalUp > 0, thresholds.scrollUpAgainToFillWindow {
                accumulatedDown = 0
                accumulatedUp += physicalUp
                if accumulatedUp >= thresholds.verticalThreshold {
                    accumulatedUp = 0
                    verticalCooldownUntil = sample.timestamp + desktopCooldown
                    verticalLockedUntilGestureEnd = sample.hasPreciseDeltas
                    return .fillActiveWindow
                }
            } else {
                accumulatedUp = 0
                accumulatedDown = 0
            }
        }

        return nil
    }
}
