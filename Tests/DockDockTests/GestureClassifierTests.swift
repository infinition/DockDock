import XCTest
@testable import DockDockCore

final class GestureClassifierTests: XCTestCase {
    func testUpwardScrollOnNativeDockRevealsCustomDock() {
        let classifier = GestureClassifier()
        let thresholds = GestureThresholds(verticalThreshold: 16, horizontalThreshold: 34)

        // Natural scrolling ON: pushing fingers UP sends negative scrollingDeltaY.
        let s1 = ScrollSample(
            deltaX: 0,
            deltaY: -10,
            isDirectionInverted: true,
            hasPreciseDeltas: true,
            isMomentum: false,
            isGestureEnded: false,
            timestamp: 1.00
        )
        XCTAssertNil(classifier.process(sample: s1, thresholds: thresholds, isDockVisible: false, isOverNativeDock: true, isOverCustomDock: false))

        let s2 = ScrollSample(
            deltaX: 0,
            deltaY: -8,
            isDirectionInverted: true,
            hasPreciseDeltas: true,
            isMomentum: false,
            isGestureEnded: false,
            timestamp: 1.02
        )
        XCTAssertEqual(
            classifier.process(sample: s2, thresholds: thresholds, isDockVisible: false, isOverNativeDock: true, isOverCustomDock: false),
            .reveal
        )
    }

    func testHorizontalSwipeSwitchesDrawerOncePerGesture() {
        let classifier = GestureClassifier()
        let thresholds = GestureThresholds(verticalThreshold: 16, horizontalThreshold: 30, naturalHorizontalSwipe: true)

        // Natural scrolling ON: swiping fingers LEFT sends negative deltaX -> next drawer (+1).
        let swipe1 = ScrollSample(
            deltaX: -35,
            deltaY: 0,
            isDirectionInverted: true,
            hasPreciseDeltas: true,
            isMomentum: false,
            isGestureEnded: false,
            timestamp: 2.00
        )
        XCTAssertEqual(
            classifier.process(sample: swipe1, thresholds: thresholds, isDockVisible: true, isOverNativeDock: false, isOverCustomDock: true),
            .switchDrawer(delta: 1)
        )

        // Continued finger movement before gesture end must not double-trigger.
        let swipeContinued = ScrollSample(
            deltaX: -40,
            deltaY: 0,
            isDirectionInverted: true,
            hasPreciseDeltas: true,
            isMomentum: false,
            isGestureEnded: false,
            timestamp: 2.04
        )
        XCTAssertNil(
            classifier.process(sample: swipeContinued, thresholds: thresholds, isDockVisible: true, isOverNativeDock: false, isOverCustomDock: true)
        )

        // Momentum samples must always be ignored.
        let momentum = ScrollSample(
            deltaX: -50,
            deltaY: 0,
            isDirectionInverted: true,
            hasPreciseDeltas: true,
            isMomentum: true,
            isGestureEnded: false,
            timestamp: 2.10
        )
        XCTAssertNil(
            classifier.process(sample: momentum, thresholds: thresholds, isDockVisible: true, isOverNativeDock: false, isOverCustomDock: true)
        )

        // End gesture + wait cooldown -> swiping RIGHT triggers previous drawer (-1).
        let endSample = ScrollSample(
            deltaX: 0,
            deltaY: 0,
            isDirectionInverted: true,
            hasPreciseDeltas: true,
            isMomentum: false,
            isGestureEnded: true,
            timestamp: 2.15
        )
        XCTAssertNil(
            classifier.process(sample: endSample, thresholds: thresholds, isDockVisible: true, isOverNativeDock: false, isOverCustomDock: true)
        )

        let swipeRight = ScrollSample(
            deltaX: 36,
            deltaY: 0,
            isDirectionInverted: true,
            hasPreciseDeltas: true,
            isMomentum: false,
            isGestureEnded: false,
            timestamp: 2.50
        )
        XCTAssertEqual(
            classifier.process(sample: swipeRight, thresholds: thresholds, isDockVisible: true, isOverNativeDock: false, isOverCustomDock: true),
            .switchDrawer(delta: -1)
        )
    }

    func testDownwardScrollHidesVisibleDock() {
        let classifier = GestureClassifier()
        let thresholds = GestureThresholds(verticalThreshold: 16, horizontalThreshold: 30)

        // Mouse wheel (discrete, natural scrolling OFF): negative deltaY scrolls down.
        let wheelDown = ScrollSample(
            deltaX: 0,
            deltaY: -2,
            isDirectionInverted: false,
            hasPreciseDeltas: false,
            isMomentum: false,
            isGestureEnded: false,
            timestamp: 3.00
        )
        XCTAssertEqual(
            classifier.process(sample: wheelDown, thresholds: thresholds, isDockVisible: true, isOverNativeDock: false, isOverCustomDock: true),
            .hide
        )
    }
}
