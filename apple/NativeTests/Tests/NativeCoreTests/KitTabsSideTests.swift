import XCTest
import CoreGraphics
@testable import NativeKit

/// The iPhone Duo rail's gate (KitTabsSide, used by NativeShell's noteTabsSide): only positive evidence means "side".
final class KitTabsSideTests: XCTestCase {
    private let down = CGRect(x: 0, y: 0, width: 84, height: 520)      // Duo closed: the bar runs down the side
    private let along = CGRect(x: 0, y: 760, width: 390, height: 83)   // iPhone: the bar runs along the bottom

    func testATallVisibleBarInAWindowIsSide() {
        XCTAssertTrue(KitTabsSide.onSide(visible: true, inWindow: true, frame: down))
    }

    func testABottomBarIsNotSide() {
        XCTAssertFalse(KitTabsSide.onSide(visible: true, inWindow: true, frame: along))
    }

    func testNoEvidenceNeverCountsAsSide() {
        // A hidden bar, a bar not yet in a window, a zero frame on the first layout pass, a square: all "not side".
        XCTAssertFalse(KitTabsSide.onSide(visible: false, inWindow: true, frame: down))
        XCTAssertFalse(KitTabsSide.onSide(visible: true, inWindow: false, frame: down))
        XCTAssertFalse(KitTabsSide.onSide(visible: true, inWindow: true, frame: .zero))
        XCTAssertFalse(KitTabsSide.onSide(visible: true, inWindow: true, frame: CGRect(x: 0, y: 0, width: 0, height: 300)))
        XCTAssertFalse(KitTabsSide.onSide(visible: true, inWindow: true, frame: CGRect(x: 0, y: 0, width: 80, height: 80)))
    }
}

/// The web view starts below the Duo-closed rail's bar, never under it (KitTabsSide.inset, used by pinUnderRail()).
final class KitRailInsetTests: XCTestCase {
    func testNoBarMeansNoInset() {
        XCTAssertEqual(KitTabsSide.inset(underBar: nil, safeTop: 47), 0)
        XCTAssertEqual(KitTabsSide.inset(underBar: .zero, safeTop: 47), 0)
    }

    func testTheWebViewClearsTheBar() {
        // Safe area stops at the status bar (47); the bar runs to 91: the page starts 44 lower.
        XCTAssertEqual(KitTabsSide.inset(underBar: CGRect(x: 0, y: 47, width: 300, height: 44), safeTop: 47), 44)
        // Safe area already includes the bar: nothing extra.
        XCTAssertEqual(KitTabsSide.inset(underBar: CGRect(x: 0, y: 47, width: 300, height: 44), safeTop: 91), 0)
    }
}
