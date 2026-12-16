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

    func testDownwardScrollWhenHiddenShowsDesktopOnlyWhenEnabled() {
        let classifier = GestureClassifier()
        let disabledThresholds = GestureThresholds(verticalThreshold: 16, horizontalThreshold: 30, scrollDownToShowDesktop: false)
        let enabledThresholds = GestureThresholds(verticalThreshold: 16, horizontalThreshold: 30, scrollDownToShowDesktop: true)

        // Natural scrolling ON: fingers moving DOWN sends positive scrollingDeltaY.
        let downSwipe = ScrollSample(
            deltaX: 0,
            deltaY: 20,
            isDirectionInverted: true,
            hasPreciseDeltas: true,
            isMomentum: false,
            isGestureEnded: false,
            timestamp: 4.00
        )

        XCTAssertNil(
            classifier.process(sample: downSwipe, thresholds: disabledThresholds, isDockVisible: false, isOverNativeDock: true, isOverCustomDock: false)
        )

        XCTAssertEqual(
            classifier.process(sample: downSwipe, thresholds: enabledThresholds, isDockVisible: false, isOverNativeDock: true, isOverCustomDock: false),
            .showDesktop
        )
    }

    func testHidingDockDoesNotChainIntoShowDesktopOnSameSwipe() {
        let classifier = GestureClassifier()
        let thresholds = GestureThresholds(verticalThreshold: 16, horizontalThreshold: 30, scrollDownToShowDesktop: true)

        let hideSwipe = ScrollSample(
            deltaX: 0,
            deltaY: 20,
            isDirectionInverted: true,
            hasPreciseDeltas: true,
            isMomentum: false,
            isGestureEnded: false,
            timestamp: 5.00
        )
        XCTAssertEqual(
            classifier.process(sample: hideSwipe, thresholds: thresholds, isDockVisible: true, isOverNativeDock: true, isOverCustomDock: false),
            .hide
        )

        // Dock becomes hidden; locks are preserved while fingers are still down.
        classifier.clearAccumulatorsPreservingLocks()

        let continuedDown = ScrollSample(
            deltaX: 0,
            deltaY: 24,
            isDirectionInverted: true,
            hasPreciseDeltas: true,
            isMomentum: false,
            isGestureEnded: false,
            timestamp: 5.04
        )
        XCTAssertNil(
            classifier.process(sample: continuedDown, thresholds: thresholds, isDockVisible: false, isOverNativeDock: true, isOverCustomDock: false)
        )

        // After gesture ends and cooldown elapses, a fresh downward swipe triggers showDesktop.
        let ended = ScrollSample(
            deltaX: 0,
            deltaY: 0,
            isDirectionInverted: true,
            hasPreciseDeltas: true,
            isMomentum: false,
            isGestureEnded: true,
            timestamp: 5.08
        )
        XCTAssertNil(
            classifier.process(sample: ended, thresholds: thresholds, isDockVisible: false, isOverNativeDock: true, isOverCustomDock: false)
        )

        let freshDown = ScrollSample(
            deltaX: 0,
            deltaY: 22,
            isDirectionInverted: true,
            hasPreciseDeltas: true,
            isMomentum: false,
            isGestureEnded: false,
            timestamp: 5.60
        )
        XCTAssertEqual(
            classifier.process(sample: freshDown, thresholds: thresholds, isDockVisible: false, isOverNativeDock: true, isOverCustomDock: false),
            .showDesktop
        )
    }

    func testScrollUpAgainWhileVisibleFillsActiveWindowWithoutChainingFromReveal() {
        let classifier = GestureClassifier()
        let enabled = GestureThresholds(verticalThreshold: 16, horizontalThreshold: 30, scrollUpAgainToFillWindow: true)
        let disabled = GestureThresholds(verticalThreshold: 16, horizontalThreshold: 30, scrollUpAgainToFillWindow: false)

        // First upward swipe reveals DockDock.
        let revealSwipe = ScrollSample(
            deltaX: 0,
            deltaY: -20,
            isDirectionInverted: true,
            hasPreciseDeltas: true,
            isMomentum: false,
            isGestureEnded: false,
            timestamp: 6.00
        )
        XCTAssertEqual(
            classifier.process(sample: revealSwipe, thresholds: enabled, isDockVisible: false, isOverNativeDock: true, isOverCustomDock: false),
            .reveal
        )

        // Continued upward motion during the SAME swipe must NOT chain into fillActiveWindow.
        let continuedUp = ScrollSample(
            deltaX: 0,
            deltaY: -24,
            isDirectionInverted: true,
            hasPreciseDeltas: true,
            isMomentum: false,
            isGestureEnded: false,
            timestamp: 6.04
        )
        XCTAssertNil(
            classifier.process(sample: continuedUp, thresholds: enabled, isDockVisible: true, isOverNativeDock: true, isOverCustomDock: true)
        )

        // End gesture and wait cooldown.
        let ended = ScrollSample(
            deltaX: 0,
            deltaY: 0,
            isDirectionInverted: true,
            hasPreciseDeltas: true,
            isMomentum: false,
            isGestureEnded: true,
            timestamp: 6.08
        )
        XCTAssertNil(
            classifier.process(sample: ended, thresholds: enabled, isDockVisible: true, isOverNativeDock: true, isOverCustomDock: true)
        )

        let secondUp = ScrollSample(
            deltaX: 0,
            deltaY: -22,
            isDirectionInverted: true,
            hasPreciseDeltas: true,
            isMomentum: false,
            isGestureEnded: false,
            timestamp: 6.60
        )
        XCTAssertNil(
            classifier.process(sample: secondUp, thresholds: disabled, isDockVisible: true, isOverNativeDock: false, isOverCustomDock: true)
        )
        XCTAssertEqual(
            classifier.process(sample: secondUp, thresholds: enabled, isDockVisible: true, isOverNativeDock: false, isOverCustomDock: true),
            .fillActiveWindow
        )
    }
}
