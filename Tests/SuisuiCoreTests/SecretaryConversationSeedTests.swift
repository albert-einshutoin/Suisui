import Foundation
import SuisuiCore
import XCTest

@MainActor
final class SecretaryConversationSeedTests: XCTestCase {
    func testStagedFirstCaptureIsDeliveredToSecretaryOnceAndTrimmed() {
        let seed = SecretaryConversationSeed()
        let requestID = UUID()

        XCTAssertTrue(seed.stage("  Plan the launch checklist  \n", requestID: requestID))
        XCTAssertEqual(seed.take(requestID: requestID), "Plan the launch checklist")
        XCTAssertNil(
            seed.take(requestID: requestID),
            "A first capture must not be replayed into a later conversation."
        )
    }

    func testBlankCaptureIsRejectedSoOnboardingCanShowAnError() {
        let seed = SecretaryConversationSeed()
        let requestID = UUID()

        XCTAssertFalse(seed.stage(" \n\t ", requestID: requestID))
        XCTAssertNil(seed.take(requestID: requestID))
    }

    func testLatestStagedCaptureReplacesAnUndeliveredOne() {
        let seed = SecretaryConversationSeed()
        let firstRequestID = UUID()
        let secondRequestID = UUID()

        XCTAssertTrue(seed.stage("First", requestID: firstRequestID))
        XCTAssertTrue(seed.stage("Second", requestID: secondRequestID))
        XCTAssertNil(seed.take(requestID: firstRequestID))
        XCTAssertEqual(seed.take(requestID: secondRequestID), "Second")
    }

    func testAnotherWindowApplyingADifferentRequestCannotTakeTheCapture() {
        let seed = SecretaryConversationSeed()
        let onboardingRequestID = UUID()
        let otherWindowRequestID = UUID()
        XCTAssertTrue(seed.stage("Plan the launch checklist", requestID: onboardingRequestID))

        // Another Secretary window opening first has its own request ID, so it
        // must not receive (or clear) the capture meant for the target window.
        XCTAssertNil(seed.take(requestID: otherWindowRequestID))
        XCTAssertEqual(seed.take(requestID: onboardingRequestID), "Plan the launch checklist")
    }

    func testCaptureForAnOpenRequestThatNeverAppliesIsNeverDeliveredElsewhere() {
        let seed = SecretaryConversationSeed()
        let unappliedRequestID = UUID()
        XCTAssertTrue(seed.stage("Plan the launch checklist", requestID: unappliedRequestID))

        // The target window never applied the request (closed, or the submit
        // was rejected). Any later Secretary open has a new request ID.
        XCTAssertNil(seed.take(requestID: UUID()))
        seed.discard(requestID: UUID())
        XCTAssertNil(seed.take(requestID: UUID()), "Discarding another request must not leak this capture.")
        seed.discard(requestID: unappliedRequestID)
        XCTAssertNil(
            seed.take(requestID: unappliedRequestID),
            "A rejected open request must leave nothing to replay."
        )
    }
}
