@testable import SuisuiCore
import XCTest

final class CockpitLayoutPolicyTests: XCTestCase {
    func testWindowRungs() {
        XCTAssertEqual(CockpitLayoutPolicy.minimumWindowWidth, 640)
        XCTAssertEqual(CockpitLayoutPolicy.standardWindowWidth, 1_024)
        XCTAssertEqual(CockpitLayoutPolicy.defaultLaunchWindowWidth, 1_180)
        XCTAssertEqual(CockpitLayoutPolicy.conversationWidth, 420)
        XCTAssertEqual(CockpitLayoutPolicy.conversationBesideWindowWidth, 1_020)
    }

    func testWidthClassChangesExactlyAtItsBoundaries() {
        XCTAssertEqual(CockpitLayoutPolicy.widthClass(contentWidth: 699), .compact)
        XCTAssertEqual(CockpitLayoutPolicy.widthClass(contentWidth: 700), .regular)
        XCTAssertEqual(CockpitLayoutPolicy.widthClass(contentWidth: 899), .regular)
        XCTAssertEqual(CockpitLayoutPolicy.widthClass(contentWidth: 900), .wide)
        XCTAssertTrue(CockpitLayoutPolicy.WidthClass.compact < .regular)
        XCTAssertTrue(CockpitLayoutPolicy.WidthClass.regular < .wide)
    }

    func testEachWindowRungGetsItsIntendedShape() {
        func shape(window: Double, conversation: Bool) -> CockpitLayoutPolicy.WidthClass {
            let takesRoom = conversation && CockpitLayoutPolicy.showsConversationBesideCanvas(windowWidth: window)
            return CockpitLayoutPolicy.widthClass(
                contentWidth: window - (takesRoom ? CockpitLayoutPolicy.conversationWidth : 0)
            )
        }
        XCTAssertEqual(shape(window: 640, conversation: false), .compact)
        XCTAssertEqual(shape(window: 1_024, conversation: false), .wide)
        XCTAssertEqual(shape(window: 1_180, conversation: false), .wide)
        XCTAssertEqual(shape(window: 1_024, conversation: true), .compact)
        XCTAssertEqual(shape(window: 1_180, conversation: true), .regular)
    }

    func testConversationCoversThePageInsteadOfSqueezingIt() {
        XCTAssertFalse(CockpitLayoutPolicy.showsConversationBesideCanvas(windowWidth: 640))
        XCTAssertFalse(CockpitLayoutPolicy.showsConversationBesideCanvas(windowWidth: 1_019))
        XCTAssertTrue(CockpitLayoutPolicy.showsConversationBesideCanvas(windowWidth: 1_020))
        // Whatever stays beside it is never narrower than a page can be.
        XCTAssertGreaterThanOrEqual(
            CockpitLayoutPolicy.conversationBesideWindowWidth - CockpitLayoutPolicy.conversationWidth,
            600
        )
    }

    func testSupportingColumnNeedsTheWideShape() {
        XCTAssertTrue(CockpitLayoutPolicy.presentsSplitRail(contentWidth: 900))
        XCTAssertFalse(CockpitLayoutPolicy.presentsSplitRail(contentWidth: 899))
    }

    func testAuthoritativeContentWidthOverridesMisreportedGeometry() {
        // GeometryReader can under- or over-report while the window settles.
        XCTAssertTrue(
            CockpitLayoutPolicy.presentsSplitRail(measuredContentWidth: 500, authoritativeContentWidth: 940)
        )
        XCTAssertFalse(
            CockpitLayoutPolicy.presentsSplitRail(measuredContentWidth: 1_050, authoritativeContentWidth: 784)
        )
        // A host without a window width uses the width it measured.
        XCTAssertTrue(
            CockpitLayoutPolicy.presentsSplitRail(measuredContentWidth: 1_050, authoritativeContentWidth: nil)
        )
    }

    func testLayoutContentWidthPrefersAuthoritativeLaunchDetail() {
        XCTAssertEqual(
            CockpitLayoutPolicy.layoutContentWidth(measuredContentWidth: 1_050, authoritativeContentWidth: 940),
            940
        )
        XCTAssertEqual(CockpitLayoutPolicy.layoutContentWidth(measuredContentWidth: 1_050), 1_050)
        XCTAssertEqual(CockpitLayoutPolicy.layoutContentWidth(measuredContentWidth: 640), 640)
    }

    func testBothColumnsStayComfortableAtTheSplitFloor() {
        let pageMargins = 48.0
        XCTAssertGreaterThanOrEqual(
            CockpitLayoutPolicy.splitMinimumContentWidth
                - pageMargins
                - CockpitLayoutPolicy.railWidth
                - CockpitLayoutPolicy.splitSpacing,
            CockpitLayoutPolicy.primaryColumnMinimumWidth
        )
    }

    func testPagesStopGrowingAtAReadableWidth() {
        XCTAssertEqual(CockpitLayoutPolicy.pageColumnWidth(spansRail: false), 760)
        XCTAssertEqual(CockpitLayoutPolicy.pageColumnWidth(spansRail: true), 1_056)
        // Calendars and boards gain from width, so they keep growing for longer.
        XCTAssertEqual(CockpitLayoutPolicy.canvasWidth, 1_680)
    }
}
