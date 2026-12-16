import CoreGraphics
import XCTest
@testable import DockDockCore

final class WindowFitterTests: XCTestCase {
    func testIsFrameFilledWithTolerance() {
        let visible = CGRect(x: 0, y: 78, width: 1800, height: 1052)

        // Exact match
        XCTAssertTrue(WindowFitter.isFrameFilled(windowFrame: visible, visibleFrame: visible))

        // Within tolerance (e.g. macOS tiling margins or Terminal row quantization)
        let slightlyInset = CGRect(x: 8, y: 86, width: 1784, height: 1036)
        XCTAssertTrue(WindowFitter.isFrameFilled(windowFrame: slightlyInset, visibleFrame: visible))

        // Half-screen window is not filled
        let halfScreen = CGRect(x: 0, y: 78, width: 900, height: 1052)
        XCTAssertFalse(WindowFitter.isFrameFilled(windowFrame: halfScreen, visibleFrame: visible))

        // Small centered window is not filled
        let small = CGRect(x: 400, y: 200, width: 1000, height: 700)
        XCTAssertFalse(WindowFitter.isFrameFilled(windowFrame: small, visibleFrame: visible))
    }

    func testNextTransitionWithFullscreenToggleEnabled() {
        // Normal window -> Fill (Fn+Ctrl+F)
        XCTAssertEqual(
            WindowFitter.nextTransition(isFullScreen: false, isAlreadyFilled: false, allowFullscreenToggle: true),
            .fill
        )

        // Already filled window -> Native Full Screen (Fn+F)
        XCTAssertEqual(
            WindowFitter.nextTransition(isFullScreen: false, isAlreadyFilled: true, allowFullscreenToggle: true),
            .enterFullScreen
        )

        // Native Full Screen window -> Exit Full Screen back to Fill (Fn+Ctrl+F)
        XCTAssertEqual(
            WindowFitter.nextTransition(isFullScreen: true, isAlreadyFilled: false, allowFullscreenToggle: true),
            .exitFullScreenToFill
        )
        XCTAssertEqual(
            WindowFitter.nextTransition(isFullScreen: true, isAlreadyFilled: true, allowFullscreenToggle: true),
            .exitFullScreenToFill
        )
    }

    func testNextTransitionWithFullscreenToggleDisabled() {
        XCTAssertEqual(
            WindowFitter.nextTransition(isFullScreen: false, isAlreadyFilled: true, allowFullscreenToggle: false),
            .fill
        )
        XCTAssertEqual(
            WindowFitter.nextTransition(isFullScreen: true, isAlreadyFilled: false, allowFullscreenToggle: false),
            .fill
        )
    }

    func testDesktopToggleDecision() {
        // Any visible window -> hide all (even if a stale snapshot existed)
        XCTAssertEqual(
            WindowFitter.decideDesktopToggleAction(hasVisibleAppsOrFinderWindows: true, hasSavedSnapshot: false),
            .hideAll
        )
        XCTAssertEqual(
            WindowFitter.decideDesktopToggleAction(hasVisibleAppsOrFinderWindows: true, hasSavedSnapshot: true),
            .hideAll
        )

        // Desktop clear + snapshot saved -> show the background app picker
        XCTAssertEqual(
            WindowFitter.decideDesktopToggleAction(hasVisibleAppsOrFinderWindows: false, hasSavedSnapshot: true),
            .showBackgroundAppPicker
        )

        // Desktop clear + nothing saved -> no-op
        XCTAssertEqual(
            WindowFitter.decideDesktopToggleAction(hasVisibleAppsOrFinderWindows: false, hasSavedSnapshot: false),
            .none
        )
    }
}
