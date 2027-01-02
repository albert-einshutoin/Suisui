import AppKit
import SuisuiCore
import SwiftUI
import XCTest
@testable import Suisui

/// Renders each desk in every shape a resized window gives it. Source-string
/// checks cannot see a card running past its column, so these measure pixels.
@MainActor
final class CockpitSplitClippingTests: XCTestCase {
    /// What the board window publishes, one per shape: compact, regular, wide.
    private let contentWidths = [
        CockpitLayoutPolicy.minimumWindowWidth,
        776,
        CockpitLayoutPolicy.defaultLaunchWindowWidth,
    ]
    /// A page beside the open conversation in a wide window.
    private let detailWidth = 776
    /// The same column after the settings scene padding and tab frame.
    private let settingsWidth = 736
    private let height = 624
    /// Room past the column where overflowing content becomes visible.
    private let gutter = 80

    func testProjectsPortfolioKeepsItsTrailingMarginInEveryShape() throws {
        let viewModel = try makeViewModel()
        try assertPageMarginInEveryShape(columnWidth: CockpitLayoutPolicy.pageColumnWidth(spansRail: true)) {
            portfolio(viewModel)
        }
    }

    func testProjectDetailOverviewKeepsItsTrailingMarginInEveryShape() throws {
        let viewModel = try makeViewModel()
        let project = try XCTUnwrap(viewModel.snapshot.projects.first { $0.title == "Layout sample 1" })
        try assertPageMarginInEveryShape {
            ProjectBoardDetail(project: project, displayMode: .constant(.overview), viewModel: viewModel)
        }
    }

    func testScheduleWeekKeepsItsTrailingMarginInEveryShape() throws {
        let viewModel = try makeViewModel()
        try assertPageMarginInEveryShape { ScheduleWorkflowView(viewModel: viewModel) }
    }

    func testInboxKeepsItsTrailingMarginInEveryShape() throws {
        let viewModel = try makeViewModel()
        XCTAssertNotNil(viewModel.createInboxTask(InboxTaskDraft(title: "Layout sample")))
        try assertPageMarginInEveryShape(columnWidth: CockpitLayoutPolicy.pageColumnWidth(spansRail: true)) {
            InboxWorkflowView(viewModel: viewModel)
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
        try assertTrailingMargin(width: settingsWidth) {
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
        try assertTrailingMargin(width: settingsWidth) {
            SettingsOverviewFeatureView(dependencies: dependencies)
        }
    }

    func testProjectsPortfolioStartsItsDeskRightBelowTheHeader() throws {
        let viewModel = try makeViewModel()
        let image = try render(width: detailWidth, scheme: .light) {
            portfolio(viewModel)
        }
        XCTAssertTrue(
            image.hasInk(x: 0..<300, y: 14..<60),
            "the header must sit at the top of the desk"
        )
        // The first row inked near both edges is the card row: it spans the column.
        let cardsTop = try XCTUnwrap(
            (60..<height).first { row in
                [100, detailWidth - 100].allSatisfy { image.hasInk(x: ($0 - 40)..<($0 + 40), y: row..<(row + 1)) }
            },
            "the cards must span the column"
        )
        var gap = 0
        for row in 24..<cardsTop {
            gap = image.hasInk(x: 0..<detailWidth, y: row..<(row + 1)) ? 0 : gap + 1
            XCTAssertLessThanOrEqual(gap, 40, "the cards must follow the header without a tall gap")
        }
    }

    private func portfolio(_ viewModel: ProjectBoardViewModel) -> ProjectsPortfolioOverview {
        ProjectsPortfolioOverview(
            viewModel: viewModel,
            smartLists: [],
            onOpenProject: { _ in },
            onOpenArchivedProject: { _ in },
            onCreateProject: {},
            onOpenSmartList: { _ in },
            onCreateSmartList: {},
            onDeleteSmartList: { _ in }
        )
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

    /// A page stops growing at its column width and centers from there, so the
    /// margin is the page margin plus half of whatever room is left over.
    private func assertPageMarginInEveryShape<Content: View>(
        columnWidth: Double = CockpitLayoutPolicy.canvasWidth,
        file: StaticString = #filePath,
        line: UInt = #line,
        @ViewBuilder content: () -> Content
    ) throws {
        for contentWidth in contentWidths {
            // A divider keeps a few points while a panel is open.
            let width = contentWidth - 8
            try assertTrailingMargin(
                width: Int(width),
                publishedWidth: contentWidth,
                file: file,
                line: line,
                margin: { usableWidth in
                    let unused = max(0, usableWidth - 2 * Double(SuisuiSpacing.xl) - columnWidth)
                    return Int(SuisuiSpacing.xl) + Int(unused / 2)
                },
                content: content
            )
        }
    }

    /// A Mac set to always show scroll bars takes their width from whatever
    /// scrolls: the whole page, or only the column inside its margins. Content
    /// must then end where the bar starts. `margin` receives the page's width.
    private func assertTrailingMargin<Content: View>(
        width: Int,
        publishedWidth: Double = 776,
        file: StaticString = #filePath,
        line: UInt = #line,
        margin: (Double) -> Int = { _ in 0 },
        @ViewBuilder content: () -> Content
    ) throws {
        for scheme in [ColorScheme.light, .dark] {
            let image = try render(width: width, publishedWidth: publishedWidth, scheme: scheme, content: content)
            let bars = image.scrollBars
            let usableWidth = bars.first { $0.upperBound == width }?.lowerBound ?? width
            let columnEdge = usableWidth - margin(Double(usableWidth))
            let edge = bars.first { $0.upperBound == columnEdge }?.lowerBound ?? columnEdge
            // The bar's own track is not page content.
            let outside = ((edge + 1)..<(width + gutter)).filter { column in
                !bars.contains { $0.contains(column) }
            }
            XCTAssertTrue(
                image.hasInk(x: (edge - 6)..<(edge - 1), y: 0..<height),
                "the rail must reach its trailing margin (\(width)pt, \(scheme))",
                file: file,
                line: line
            )
            XCTAssertFalse(
                image.hasInk(x: outside, y: 0..<height),
                "nothing may run past the trailing margin (\(width)pt, \(scheme))",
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
        publishedWidth: Double = 776,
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
            // The published width can be a divider wider than the real column.
            .environment(\.cockpitAuthoritativeContentWidth, publishedWidth)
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
        return RenderedDesk(bitmap: bitmap, scrollBars: permanentScrollBars(in: host))
    }

    /// Columns taken by vertical scroll bars that are always shown. Overlay
    /// scroll bars float over the content and take none.
    private func permanentScrollBars(in host: NSView) -> [Range<Int>] {
        var bars: [Range<Int>] = []
        var pending = host.subviews
        while let view = pending.popLast() {
            pending.append(contentsOf: view.subviews)
            guard let scrollView = view as? NSScrollView,
                  scrollView.scrollerStyle == .legacy,
                  let scroller = scrollView.verticalScroller, scroller.isHidden == false
            else { continue }
            let frame = scroller.convert(scroller.bounds, to: host)
            bars.append(Int(frame.minX.rounded())..<Int(frame.maxX.rounded()))
        }
        return bars
    }
}

private struct RenderedDesk {
    let bitmap: NSBitmapImageRep
    let scrollBars: [Range<Int>]

    /// True when any pixel (top-left origin) differs visibly from the magenta backdrop.
    func hasInk(x: some Collection<Int>, y: Range<Int>) -> Bool {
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
