import SuisuiCore
import XCTest

@MainActor
final class SecretaryConversationSeedTests: XCTestCase {
    func testStagedFirstCaptureIsDeliveredToSecretaryOnceAndTrimmed() {
        let seed = SecretaryConversationSeed()

        XCTAssertTrue(seed.stage("  Plan the launch checklist  \n"))
        XCTAssertEqual(seed.take(), "Plan the launch checklist")
        XCTAssertNil(seed.take(), "A first capture must not be replayed into a later conversation.")
    }

    func testBlankCaptureIsRejectedSoOnboardingCanShowAnError() {
        let seed = SecretaryConversationSeed()

        XCTAssertFalse(seed.stage(" \n\t "))
        XCTAssertNil(seed.take())
    }

    func testLatestStagedCaptureReplacesAnUndeliveredOne() {
        let seed = SecretaryConversationSeed()

        XCTAssertTrue(seed.stage("First"))
        XCTAssertTrue(seed.stage("Second"))
        XCTAssertEqual(seed.take(), "Second")
    }
}
