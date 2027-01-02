import SuisuiCore
import XCTest
@testable import Suisui

final class LocalizedDisplayTests: XCTestCase {
    /// Pending Actions shows these labels to people deciding whether to approve,
    /// so identifiers the engine uses must not leak into the row.
    func testCapabilityLabelsNeverShowKnownInternalIdentifiers() {
        let known = ActionTool.allCases.map(\.rawValue) + [
            "permission.calendar", "permission.reminders", "permission.notifications",
            "permission.fileAccess", "permission.microphone",
            "connected_mac_required", "provider_execution_approval",
        ]
        for identifier in known {
            XCTAssertNotEqual(localizedCapabilityLabel(identifier), identifier)
        }
    }

    func testExternalCapabilityLabelsNameTheServerAndItsTool() {
        for identifier in ["mcp.notes.create.page", "connector.notes.create.page"] {
            let label = localizedCapabilityLabel(identifier)
            XCTAssertTrue(label.contains("notes"), label)
            XCTAssertTrue(label.contains("create.page"), label)
        }
    }

    /// Hiding an unknown capability would hide what the user is approving.
    func testUnknownCapabilityLabelsStayVisible() {
        for identifier in ["future.capability", "webhook.notes.create", ""] {
            XCTAssertEqual(localizedCapabilityLabel(identifier), identifier)
        }
    }

    /// Settings status text is produced as plain strings in Core, so a sentence
    /// missing from the catalog silently ships in English to Japanese users.
    func testEverySettingsStatusSentenceHasJapaneseText() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appendingPathComponent("Sources/SuisuiCore/App/AppSettings.swift"),
            encoding: .utf8
        )
        let bundle = try XCTUnwrap(localizedDisplayBundle(for: .japanese))
        // Whole sentences, and values assigned to a label or a result message.
        let patterns = [
            #""([A-Z][^"\\\n]* [^"\\\n]*\.)""#,
            #"(?:Label|Message)(?:: | = )"([A-Z][^"\\\n]*)""#,
        ]
        var sentences = Set<String>()
        for pattern in patterns {
            let regex = try NSRegularExpression(pattern: pattern)
            for match in regex.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
                sentences.insert(String(source[try XCTUnwrap(Range(match.range(at: 1), in: source))]))
            }
        }
        XCTAssertGreaterThan(sentences.count, 50)
        // Read aloud by the selected voice, which has its own Japanese sentence.
        sentences.remove("Suisui local voice test is ready.")
        let missing = sentences.filter {
            bundle.localizedString(forKey: $0, value: "\u{0}", table: nil) == "\u{0}"
        }
        XCTAssertEqual(missing.sorted(), [])
    }

    /// A key passed to `String(localized:)` but absent from the catalog falls
    /// back to English without any warning.
    func testEveryLocalizedLiteralHasJapaneseText() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let bundle = try XCTUnwrap(localizedDisplayBundle(for: .japanese))
        let regex = try NSRegularExpression(
            pattern: #"(?:String\(localized: |localizedDisplay\()(?:[^"\n]{0,60}\? )?"((?:[^"\\]|\\.)*)"(?: : "((?:[^"\\]|\\.)*)")?"#
        )
        var keys = Set<String>()
        for target in ["SuisuiApp", "SuisuiCore"] {
            let files = try XCTUnwrap(FileManager.default.enumerator(
                at: sources.appendingPathComponent(target), includingPropertiesForKeys: nil
            ))
            for case let file as URL in files where file.pathExtension == "swift" {
                let source = try String(contentsOf: file, encoding: .utf8)
                for match in regex.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
                    for group in 1...2 {
                        guard let range = Range(match.range(at: group), in: source) else { continue }
                        keys.insert(source[range].replacingOccurrences(of: "\\\"", with: "\""))
                    }
                }
            }
        }
        XCTAssertGreaterThan(keys.count, 500)
        let missing = keys.filter {
            // Interpolated literals use a generated format key.
            !$0.isEmpty && !$0.contains("\\(") && bundle.localizedString(forKey: $0, value: "\u{0}", table: nil) == "\u{0}"
        }
        XCTAssertEqual(missing.sorted(), [])
    }

    /// SwiftUI looks up an interpolated literal by a generated format key
    /// (`%@` for text, `%lld` for integers). Without that key the whole
    /// sentence, usually what VoiceOver reads, ships in English.
    func testEveryInterpolatedViewLiteralHasJapaneseText() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bundle = try XCTUnwrap(localizedDisplayBundle(for: .japanese))
        let catalogURL = try XCTUnwrap(bundle.url(forResource: "Localizable", withExtension: "strings"))
        let catalog = try XCTUnwrap(NSDictionary(contentsOf: catalogURL) as? [String: String])
        func normalized(_ key: String) -> String {
            key.replacingOccurrences(of: #"%(\d+\$)?(lld|d|@)"#, with: "%?", options: .regularExpression)
        }
        let known = Set(catalog.keys.map(normalized))
        // Balanced to three levels, which covers `\(localizedDisplay(value(x)))`.
        let interpolation = #"\\\((?:[^()\n]|\((?:[^()\n]|\([^()\n]*\))*\))*\)"#
        let literal = #""((?:[^"\\\n]|"# + interpolation + #"|\\[^(\n])*)""#
        let regex = try NSRegularExpression(
            pattern: #"(?:\b(?:Text|Button|Label|Toggle|Section|LabeledContent)|\.(?:accessibility(?:Label|Hint|Value)|help))\(\s*(?:[^"\n]{0,60}\? )?"#
                + literal + "(?: : " + literal + ")?"
        )
        var sentences = Set<String>()
        let files = try XCTUnwrap(FileManager.default.enumerator(
            at: root.appendingPathComponent("Sources/SuisuiApp"), includingPropertiesForKeys: nil
        ))
        for case let file as URL in files where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            for match in regex.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
                for group in 1...2 {
                    guard let range = Range(match.range(at: group), in: source),
                          source[range].contains("\\(") else { continue }
                    let key = source[range].replacingOccurrences(
                        of: interpolation, with: "%?", options: .regularExpression
                    )
                    // Values joined only by punctuation have nothing to translate.
                    if key.range(of: "[A-Za-z]{2}", options: .regularExpression) != nil {
                        sentences.insert(key)
                    }
                }
            }
        }
        // Only proves the scan still finds literals; the screens hold 27 today.
        XCTAssertGreaterThan(sentences.count, 20)
        XCTAssertEqual(sentences.filter { !known.contains($0) }.sorted(), [])
    }
}
