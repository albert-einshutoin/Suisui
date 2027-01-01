import XCTest
@testable import Suisui

@MainActor
final class SuisuiComposerModelTests: XCTestCase {
    func testFocusIsGivenOncePerRequest() {
        let model = SuisuiComposerModel()
        XCTAssertFalse(model.takePendingFocus(), "A field that merely appears must not take the keyboard")

        model.compose()
        XCTAssertTrue(model.takePendingFocus())
        // A rebuilt split-view column asks again for the same request.
        XCTAssertFalse(model.takePendingFocus())

        model.compose()
        XCTAssertTrue(model.takePendingFocus())
    }

    func testAskingForFocusKeepsHalfTypedText() {
        let model = SuisuiComposerModel()
        model.capture.input = "Buy milk"

        model.compose()
        XCTAssertEqual(model.capture.input, "Buy milk")

        model.compose("Plan tomorrow: ")
        XCTAssertEqual(model.capture.input, "Plan tomorrow: ")
    }
}
