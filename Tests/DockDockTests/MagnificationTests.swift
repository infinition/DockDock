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
}
