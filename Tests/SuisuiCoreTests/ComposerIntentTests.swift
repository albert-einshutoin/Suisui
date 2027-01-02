import XCTest
@testable import SuisuiCore

final class ComposerIntentTests: XCTestCase {
    func testNotesStayNotes() {
        for note in [
            "", "   ", "牛乳を買う", "請求書を送る 明日", "歯医者 金曜15時", "来週の資料作成",
            "牛乳買って", "ほしいものリストの整理",
            "Plan the launch", "Buy milk", "Send the invoice tomorrow", "Whatever is left from Monday",
            "Show metrics to the team", "Howard: call back", "Pleased customers survey",
        ] {
            XCTAssertEqual(ComposerIntent.suggested(for: note), .add, note)
        }
    }

    func testQuestionsAndRequestsGoToSuisui() {
        for request in [
            "今日の予定は？", "明日は何がありますか", "遅れている仕事を見せて", "明日の計画を立ててください。",
            "金曜に歯医者を入れて", "議事録をまとめて！", "この件、お願いします", "次に何をすればいい?",
            "What is overdue", "what's next?", "Show me what is overdue", "Could you plan tomorrow",
            "Please  move this to Friday", "How much is left today",
        ] {
            XCTAssertEqual(ComposerIntent.suggested(for: request), .ask, request)
        }
    }
}
