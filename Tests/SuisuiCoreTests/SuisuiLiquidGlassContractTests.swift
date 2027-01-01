import Foundation
import XCTest

final class SuisuiLiquidGlassContractTests: XCTestCase {
    func testLiquidGlassModuleUsesAvailabilityFallbackAndSemanticTokens() throws {
        let source = try readSource("Sources/SuisuiApp/Views/SuisuiLiquidGlass.swift")

        XCTAssertTrue(source.contains("#available(macOS 26.0, *)"))
        XCTAssertTrue(source.contains(".glassEffect("))
        XCTAssertTrue(source.contains(".soloCard()"), "older systems get the solid card")
        XCTAssertTrue(source.contains("func suisuiLiquidGlassCapturePanel()"))
        XCTAssertFalse(source.contains("NavigationSplitView"))
        XCTAssertFalse(source.contains(".toolbar"))
    }

    func testVoiceCaptureControlPanelUsesLiquidGlassCaptureSurface() throws {
        let source = try readSource("Sources/SuisuiApp/Views/VoiceCaptureView.swift")

        XCTAssertTrue(source.contains(".suisuiLiquidGlassCapturePanel()"))
        XCTAssertTrue(source.contains("voice-command-understood-rail"))
        XCTAssertTrue(source.contains("voice-command-context-rail"))
        XCTAssertTrue(source.contains("voice-command-listening-hero"))
        XCTAssertTrue(source.contains("struct VoiceListeningOrb"))
    }

    func testSettingsAppearanceUsesPlainSystemPickers() throws {
        let source = try readSource("Sources/SuisuiApp/Views/SettingsAppearanceSection.swift")

        // A form row already has a surface; glass on top made two controls compete.
        XCTAssertFalse(source.contains("suisuiLiquidGlass"))
        XCTAssertTrue(source.contains("settings-theme-picker"))
        XCTAssertTrue(source.contains("settings-language-picker"))
    }

    private func readSource(_ relativePath: String) throws -> String {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        return try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }
}
