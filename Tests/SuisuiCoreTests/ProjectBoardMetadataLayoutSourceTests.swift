import Foundation
import XCTest

final class ProjectBoardMetadataLayoutSourceTests: XCTestCase {
    func testEveryTaskRowAndCardSpeaksTheFullMetadata() throws {
        let row = try readPackageFile("Sources/SuisuiApp/Views/ProjectBoardTaskRow.swift")
        let card = try boardTaskCardSource()
        let spoken = try slice(row, from: "var suisuiAccessibilityMetadataValue: String", to: "var suisuiRecurrenceLabel")

        XCTAssertTrue(spoken.contains("localizedDisplay(status.title)"))
        XCTAssertTrue(spoken.contains("localizedDisplay(priority.label)"))
        XCTAssertTrue(spoken.contains("localizedTaskDueLabel(self) ?? localizedDisplay(\"No due date\")"))
        XCTAssertTrue(spoken.contains("suisuiRecurrenceLabel"))

        // The visible line may shorten or leave values out; the spoken one never does.
        for source in [row, card] {
            XCTAssertTrue(source.contains(".accessibilityValue(task.suisuiAccessibilityMetadataValue)"))
            XCTAssertTrue(source.contains(".accessibilityLabel(\"Open task \\(task.title)\")"))
            XCTAssertTrue(source.contains(".accessibilityElement(children: .combine)"))
        }
        XCTAssertTrue(card.contains(".accessibilityIdentifier(\"task-card-open-details-\\(task.id)\")"))
        XCTAssertFalse(card.contains(".accessibilityIdentifier(\"task-card-open-details\")"))
    }

    func testTheVisibleLineIsOneTextAndWritesLatenessOut() throws {
        let row = try readPackageFile("Sources/SuisuiApp/Views/ProjectBoardTaskRow.swift")
        let card = try boardTaskCardSource()
        let line = try slice(row, from: "var suisuiSupportingLine: String?", to: "var suisuiAccessibilityMetadataValue")

        // `todayDueDisplayLabel` spells out how late a task is, so the red is never the only sign.
        XCTAssertTrue(line.contains("todayDueDisplayLabel("))
        XCTAssertTrue(line.contains("components.joined(separator: \" · \")"))
        XCTAssertTrue(row.contains("Text(verbatim: supportingLine)"))
        XCTAssertTrue(card.contains("Text(verbatim: supportingLine)"))
        XCTAssertTrue(card.contains(".accessibilityIdentifier(\"task-card-metadata-strip-\\(task.id)\")"))
    }

    func testOnlyTheChosenCardShowsItsDescriptionAndMoves() throws {
        let card = try boardTaskCardSource()
        let details = try readPackageFile("Sources/SuisuiApp/Views/ProjectBoardDetailViews.swift")
        let context = try slice(
            details,
            from: "private struct SelectedTaskContextPanel: View",
            to: "private struct BoardTaskDragPreview: View"
        )

        XCTAssertTrue(card.contains("if isSelected {\n                SelectedTaskContextPanel("))
        XCTAssertTrue(card.contains(".accessibilityAddTraits(isSelected ? .isSelected : [])"))
        XCTAssertFalse(card.contains("Text(task.detail)"))
        XCTAssertTrue(context.contains("Text(task.detail)"))
        XCTAssertTrue(context.contains("TaskStatusMoveControls("))
        XCTAssertTrue(context.contains(".accessibilityIdentifier(\"selected-task-context-\\(task.id)\")"))
        // A translucent card lost its text over some window backdrops.
        XCTAssertTrue(card.contains("shape.fill(SuisuiSurface.groupedContent)"))
        XCTAssertFalse(card.contains("Material"))
    }

    func testMetadataLocalizationCatalogCoversStatusPriorityAndDatelessValues() throws {
        let english = try readPackageFile("Sources/SuisuiApp/Resources/en.lproj/Localizable.strings")
        let japanese = try readPackageFile("Sources/SuisuiApp/Resources/ja.lproj/Localizable.strings")

        for (key, englishValue, japaneseValue) in [
            ("Planned", "Planned", "予定"),
            ("Low", "Low", "低"),
            ("Medium", "Medium", "中"),
            ("High", "High", "高"),
            ("No due date", "No due date", "期限なし")
        ] {
            XCTAssertEqual(localizationValue(for: key, in: english), englishValue)
            XCTAssertEqual(localizationValue(for: key, in: japanese), japaneseValue)
            XCTAssertEqual(localizationKeyCount(key, in: english), 1)
            XCTAssertEqual(localizationKeyCount(key, in: japanese), 1)
        }
    }

    private func boardTaskCardSource() throws -> String {
        try slice(
            try readPackageFile("Sources/SuisuiApp/Views/ProjectBoardDetailViews.swift"),
            from: "private struct BoardTaskCard: View",
            to: "private struct SelectedTaskContextPanel: View"
        )
    }

    private func slice(_ source: String, from start: String, to end: String) throws -> String {
        let startRange = try XCTUnwrap(source.range(of: start), "missing \(start)")
        let endRange = try XCTUnwrap(
            source.range(of: end, range: startRange.upperBound..<source.endIndex),
            "missing \(end) after \(start)"
        )
        return String(source[startRange.lowerBound..<endRange.lowerBound])
    }

    private func localizationValue(for key: String, in catalog: String) -> String? {
        let prefix = "\"\(key)\" = \""
        guard let start = catalog.range(of: prefix) else { return nil }
        let suffix = catalog[start.upperBound...]
        guard let end = suffix.range(of: "\";") else { return nil }
        return String(suffix[..<end.lowerBound])
    }

    private func localizationKeyCount(_ key: String, in catalog: String) -> Int {
        catalog.components(separatedBy: "\"\(key)\" = ").count - 1
    }

    private func readPackageFile(_ relativePath: String) throws -> String {
        try String(
            contentsOf: packageRoot().appendingPathComponent(relativePath),
            encoding: .utf8
        )
    }

    private func packageRoot() -> URL {
        var url = URL(fileURLWithPath: #filePath)
        while url.pathComponents.count > 1 {
            url.deleteLastPathComponent()
            if FileManager.default.fileExists(atPath: url.appendingPathComponent("Package.swift").path) {
                return url
            }
        }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    }
}
