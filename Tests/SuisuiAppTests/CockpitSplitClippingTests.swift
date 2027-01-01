import AppKit
import SuisuiCore
import SwiftUI
import XCTest
@testable import Suisui

/// Renders split desks in the narrower column the 1024pt window really gives
/// them, while the board still publishes 784pt. Source-string checks cannot see
/// a rail running past its column, so these measure pixels.
@MainActor
final class CockpitSplitClippingTests: XCTestCase {
    /// Detail column of a 1024pt window after the sidebar and its divider.
    private let detailWidth = 776
    /// The same column after the settings scene padding and tab frame.
    private let settingsWidth = 736
    private let height = 624
    /// Room past the column where overflowing content becomes visible.
    private let gutter = 80

    func testProjectsPortfolioKeepsItsTrailingMargin() throws {
        let viewModel = try makeViewModel()
        try assertTrailingMargin(18, width: detailWidth) {
            ProjectsPortfolioOverview(viewModel: viewModel) { _ in }
        }
    }

    func testProjectDetailOverviewKeepsItsTrailingMargin() throws {
        let viewModel = try makeViewModel()
        let project = try XCTUnwrap(viewModel.snapshot.projects.first { $0.title == "Layout sample 1" })
        try assertTrailingMargin(18, width: detailWidth) {
            ProjectBoardDetail(project: project, displayMode: .constant(.overview), viewModel: viewModel)
        }
    }

    func testScheduleWeekKeepsItsTrailingMargin() throws {
        let viewModel = try makeViewModel()
        try assertTrailingMargin(14, width: detailWidth) {
            ScheduleWorkflowView(viewModel: viewModel)
        }
    }

    func testAISettingsStayInsideTheTabFrame() throws {
        let settings = AppSettingsViewModel(
            settingsStore: DefaultSettingsStore(),
            secretStore: EmptySecretStore(),
            refreshProviderSecretStatusesOnInit: false
        )
        let context = SettingsAIDependencies(
            shortcutSettingsViewModel: ShortcutSettingsViewModel(client: IdleShortcutClient()),
            makeTextToSpeechPreviewer: { SilentPreviewer() }
        )
        try assertTrailingMargin(0, width: settingsWidth) {
            SettingsAIFeatureView(settingsViewModel: settings, context: context)
        }
    }

    func testSettingsOverviewStaysInsideTheTabFrame() throws {
        let dependencies = SettingsOverviewDependencies(
            groups: readinessGroups,
            showAdvanced: .constant(false),
            syncStatusLabel: "",
            syncValueLabel: "",
            syncBoundaryLabel: "",
            syncTone: .neutral,
            mcpStatusLabel: "",
            mcpValueLabel: "",
            mcpBoundaryLabel: "",
            mcpTone: .neutral,
            performReadinessAction: { _ in },
            rerunOnboarding: {}
        )
        try assertTrailingMargin(0, width: settingsWidth) {
            SettingsOverviewFeatureView(dependencies: dependencies)
        }
    }

    func testProjectsPortfolioStartsItsDeskRightBelowTheHeader() throws {
        let viewModel = try makeViewModel()
        let image = try render(width: detailWidth, scheme: .light) {
            ProjectsPortfolioOverview(viewModel: viewModel) { _ in }
        }
        XCTAssertTrue(
            image.hasInk(x: 0..<300, y: 14..<60),
            "the header must sit at the top of the desk"
        )
        // The first card row spans the whole column now that no rail sits beside it.
        for x in [100, detailWidth - 100] {
            XCTAssertTrue(
                image.hasInk(x: (x - 60)..<(x + 60), y: 130..<140),
                "the cards must follow the header without a tall gap"
            )
        }
    }

    private let readinessGroups = [
        SettingsReadinessRowGroup(group: .readyNow, rows: ["ai", "stt", "tts"].map {
            SettingsReadinessRow(
                id: $0,
                title: "Layout sample",
                detail: "A readiness explanation long enough to reach the trailing edge of its rail.",
                state: .ready,
                group: .readyNow,
                action: nil
            )
        }),
    ]

    private func assertTrailingMargin<Content: View>(
        _ margin: Int,
        width: Int,
        file: StaticString = #filePath,
        line: UInt = #line,
        @ViewBuilder content: () -> Content
    ) throws {
        for scheme in [ColorScheme.light, .dark] {
            let image = try render(width: width, scheme: scheme, content: content)
            let edge = width - margin
            XCTAssertTrue(
                image.hasInk(x: (edge - 6)..<(edge - 1), y: 0..<height),
                "the rail must reach its trailing margin (\(scheme))",
                file: file,
                line: line
            )
            XCTAssertFalse(
                image.hasInk(x: (edge + 1)..<(width + gutter), y: 0..<height),
                "nothing may run past the trailing margin (\(scheme))",
                file: file,
                line: line
            )
        }
    }

    private func makeViewModel() throws -> ProjectBoardViewModel {
        let connection = try SQLiteConnection(path: ":memory:")
        try SQLiteMigrationRunner.migrate(connection: connection, migrations: CoreMigrations.current)
        let viewModel = ProjectBoardViewModel(store: SQLiteProjectBoardStore(connection: connection))
        viewModel.load()
        for number in 1...4 {
            XCTAssertNotNil(viewModel.createProject(title: "Layout sample \(number)"))
        }
        return viewModel
    }

    private func render<Content: View>(
        width: Int,
        scheme: ColorScheme,
        @ViewBuilder content: () -> Content
    ) throws -> RenderedDesk {
        let canvasWidth = width + gutter
        let host = NSHostingView(
            rootView: HStack(spacing: 0) {
                content().frame(width: CGFloat(width), height: CGFloat(height))
                Spacer(minLength: 0)
            }
            .frame(width: CGFloat(canvasWidth), height: CGFloat(height))
            // No desk uses this color, so any surface stands out in both schemes.
            .background(Color(red: 1, green: 0, blue: 1))
            .environment(\.colorScheme, scheme)
            // The board publishes window width minus the sidebar cap, which is
            // wider than the column a desk is actually given.
            .environment(\.cockpitAuthoritativeContentWidth, CockpitLayoutPolicy.standardContentWidth)
        )
        host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        host.frame = NSRect(x: 0, y: 0, width: canvasWidth, height: height)
        // An unordered window gives SwiftUI a real layout pass without
        // showing anything on, or taking focus from, the user's desktop.
        let window = NSWindow(
            contentRect: host.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        host.layoutSubtreeIfNeeded()

        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: canvasWidth,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        bitmap.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return RenderedDesk(bitmap: bitmap)
    }
}

private struct RenderedDesk {
    let bitmap: NSBitmapImageRep

    /// True when any pixel (top-left origin) differs visibly from the magenta backdrop.
    func hasInk(x: Range<Int>, y: Range<Int>) -> Bool {
        y.contains { row in
            x.contains { column in
                guard let color = bitmap.colorAt(x: column, y: row) else { return false }
                return color.greenComponent > 0.2
                    || min(color.redComponent, color.blueComponent) < 0.8
            }
        }
    }
}

private struct DefaultSettingsStore: AppSettingsStore {
    func load() throws -> AppSettings { AppSettings() }
    func save(_: AppSettings) throws {}
}

private struct EmptySecretStore: SecretStore {
    func save(_: String, for _: SecretKey) throws {}
    func read(_: SecretKey) throws -> String? { nil }
    func delete(_: SecretKey) throws {}
}

private struct IdleShortcutClient: ShortcutClient {
    func state() -> ShortcutRegistrationState { ShortcutRegistrationState() }
    func registerVoiceCaptureShortcut(_: SuisuiCore.KeyboardShortcut) throws -> ShortcutRegistrationState { state() }
    func unregisterVoiceCaptureShortcut() throws -> ShortcutRegistrationState { state() }
}

private struct SilentPreviewer: TextToSpeechPreviewing {
    func playPreview(_: TextToSpeechRequest) async throws {}
}
