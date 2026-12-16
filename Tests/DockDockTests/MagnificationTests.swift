import CoreGraphics
import XCTest
@testable import DockDockCore

final class MagnificationTests: XCTestCase {
    func testScaleBoundsAndSymmetry() {
        let base: CGFloat = 50
        let maxScale: CGFloat = 1.5

        let peak = MagnificationMath.scale(distance: 0, baseSize: base, maxScale: maxScale, enabled: true)
        XCTAssertEqual(peak, maxScale, accuracy: 0.0001)

        let left = MagnificationMath.scale(distance: -40, baseSize: base, maxScale: maxScale, enabled: true)
        let right = MagnificationMath.scale(distance: 40, baseSize: base, maxScale: maxScale, enabled: true)
        XCTAssertEqual(left, right, accuracy: 0.0001)
        XCTAssertGreaterThan(left, 1.0)
        XCTAssertLessThan(left, maxScale)

        let far = MagnificationMath.scale(distance: 500, baseSize: base, maxScale: maxScale, enabled: true)
        XCTAssertEqual(far, 1.0, accuracy: 0.0001)

        let disabled = MagnificationMath.scale(distance: 0, baseSize: base, maxScale: maxScale, enabled: false)
        XCTAssertEqual(disabled, 1.0, accuracy: 0.0001)
    }

    func testRowLayoutExpandsCenteredOnHover() {
        let resting = MagnificationMath.computeRowLayout(
            itemCount: 5,
            baseSize: 50,
            spacing: 10,
            maxScale: 1.5,
            magnificationEnabled: true,
            hoverX: nil,
            containerCenterX: 300
        )
        XCTAssertEqual(resting.items.count, 5)
        XCTAssertEqual(resting.totalContentWidth, 290, accuracy: 0.01)
        XCTAssertEqual(resting.items[2].centerX, 300, accuracy: 0.01)

        let hovered = MagnificationMath.computeRowLayout(
            itemCount: 5,
            baseSize: 50,
            spacing: 10,
            maxScale: 1.5,
            magnificationEnabled: true,
            hoverX: 300,
            containerCenterX: 300
        )
        XCTAssertGreaterThan(hovered.totalContentWidth, resting.totalContentWidth)
        XCTAssertEqual(hovered.items[2].scale, 1.5, accuracy: 0.01)
        XCTAssertEqual(hovered.items[2].centerX, 300, accuracy: 0.01)
    }

    func testFixedSlotLayoutPreservesWidthAndCentersOnHover() {
        let resting = MagnificationMath.computeFixedSlotLayout(
            itemCount: 5,
            baseSize: 54,
            spacing: 11,
            maxScale: 1.4,
            magnificationEnabled: true,
            hoverX: nil,
            containerCenterX: 300
        )
        let hovered = MagnificationMath.computeFixedSlotLayout(
            itemCount: 5,
            baseSize: 54,
            spacing: 11,
            maxScale: 1.4,
            magnificationEnabled: true,
            hoverX: 300,
            containerCenterX: 300
        )

        XCTAssertEqual(resting.totalContentWidth, hovered.totalContentWidth, accuracy: 0.001)
        for i in 0..<5 {
            XCTAssertEqual(resting.items[i].centerX, hovered.items[i].centerX, accuracy: 0.001)
        }
        XCTAssertEqual(hovered.items[2].scale, 1.4, accuracy: 0.01)
        XCTAssertEqual(resting.items[2].scale, 1.0, accuracy: 0.001)
    }

    func testFixedWidthWavePreservesOuterBoundsAndCreatesLocalSeparation() {
        let resting = MagnificationMath.computeFixedWidthWaveLayout(
            itemCount: 6,
            baseSize: 54,
            spacing: 11,
            maxScale: 1.45,
            magnificationEnabled: true,
            hoverX: nil,
            containerCenterX: 400
        )
        let hoverTargetX = resting.items[2].centerX
        let hovered = MagnificationMath.computeFixedWidthWaveLayout(
            itemCount: 6,
            baseSize: 54,
            spacing: 11,
            maxScale: 1.45,
            magnificationEnabled: true,
            hoverX: hoverTargetX,
            containerCenterX: 400
        )

        // Bar width and outer icon anchors stay strictly fixed.
        XCTAssertEqual(hovered.totalContentWidth, resting.totalContentWidth, accuracy: 0.001)
        XCTAssertEqual(hovered.items.first!.centerX, resting.items.first!.centerX, accuracy: 0.001)
        XCTAssertEqual(hovered.items.last!.centerX, resting.items.last!.centerX, accuracy: 0.001)

        // Neighbors immediately adjacent to the hovered icon push apart wider than resting stride.
        let restStride = resting.items[3].centerX - resting.items[2].centerX
        let waveStride = hovered.items[3].centerX - hovered.items[2].centerX
        XCTAssertGreaterThan(waveStride, restStride)
        XCTAssertEqual(hovered.items[2].scale, 1.45, accuracy: 0.01)
    }
}
