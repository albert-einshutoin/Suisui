import Foundation

/// One ladder of widths for every desk. Each desk reads the width it is given
/// and changes shape; nothing is ever pushed past the window edge.
///
/// ## Shapes (by detail content width)
/// | Content | `WidthClass` | Shape |
/// | --- | --- | --- |
/// | <`regularContentWidth` (700) | `.compact` | one column, controls wrap or move into menus |
/// | 700–899 | `.regular` | one centered column, at most `readingColumnWidth` (760) wide |
/// | ≥`splitMinimumContentWidth` (900) | `.wide` | main column with supporting content beside it |
///
/// ## Window rungs
/// | Window | Alone | With the conversation open |
/// | --- | --- | --- |
/// | `defaultLaunchWindowWidth` (1180) | 1180, wide | 760, regular |
/// | `standardWindowWidth` (1024) | 1024, wide | 604, compact |
/// | <`conversationBesideWindowWidth` (1020) | window width | the conversation covers the page |
/// | `minimumWindowWidth` (640) | 640, compact | the conversation covers the page |
///
/// There is no sidebar: a page owns the full window. Only the conversation or
/// the details panel takes width away, and only while the user has it open.
///
/// ## Supporting column
/// Always `railWidth` (280) wide, on every desk. Without room it moves **below**
/// the main column; it is never dropped and never squeezed.
public enum CockpitLayoutPolicy {
    public static let standardWindowWidth = 1_024.0
    public static let minimumWindowWidth = 640.0
    /// Matches `ProjectBoardWindowMetrics.defaultWidth` so launch and policy share one rung.
    public static let defaultLaunchWindowWidth = 1_180.0
    /// The conversation beside a page, and the least a page keeps next to it.
    public static let conversationWidth = 420.0
    public static let conversationBesideWindowWidth = conversationWidth + 600.0
    /// One width for every supporting column; it holds full-size actions.
    public static let railWidth = 280.0
    public static let splitSpacing = 16.0
    /// Two columns only when both stay comfortable: a 556pt main column beside
    /// the rail, inside the page margins. Anything narrower reads better as one column.
    public static let splitMinimumContentWidth = 900.0
    /// Below this, side-by-side controls stop fitting at full size.
    public static let regularContentWidth = 700.0
    /// Longest comfortable line for lists and text. Wider windows add margin or
    /// a rail instead of stretching every row across the screen.
    public static let readingColumnWidth = 760.0
    /// Soft floor for the primary column beside the rail.
    public static let primaryColumnMinimumWidth = 556.0

    /// How wide a page grows before it gets margins instead. The shared field
    /// at the bottom uses the same number, so both always line up.
    public static func pageColumnWidth(spansRail: Bool) -> Double {
        spansRail ? readingColumnWidth + splitSpacing + railWidth : readingColumnWidth
    }

    /// Calendars and boards use the whole window up to here.
    public static let canvasWidth = 1680.0

    /// The three shapes a desk can take.
    public enum WidthClass: String, CaseIterable, Comparable, Sendable {
        case compact
        case regular
        case wide

        public static func < (lhs: Self, rhs: Self) -> Bool {
            lhs.order < rhs.order
        }

        private var order: Int {
            switch self {
            case .compact: 0
            case .regular: 1
            case .wide: 2
            }
        }
    }

    public static func widthClass(contentWidth: Double) -> WidthClass {
        if contentWidth >= splitMinimumContentWidth { return .wide }
        return contentWidth >= regularContentWidth ? .regular : .compact
    }

    /// Beside the page while both stay usable; otherwise it covers the page, so
    /// neither of them is ever squeezed into a strip.
    public static func showsConversationBesideCanvas(windowWidth: Double) -> Bool {
        windowWidth >= conversationBesideWindowWidth
    }

    public static func presentsSplitRail(contentWidth: Double) -> Bool {
        contentWidth >= splitMinimumContentWidth
    }

    /// The published window width wins; a host without one uses what it measures.
    public static func presentsSplitRail(
        measuredContentWidth: Double,
        authoritativeContentWidth: Double?
    ) -> Bool {
        presentsSplitRail(
            contentWidth: layoutContentWidth(
                measuredContentWidth: measuredContentWidth,
                authoritativeContentWidth: authoritativeContentWidth
            )
        )
    }

    public static func layoutContentWidth(
        measuredContentWidth: Double,
        authoritativeContentWidth: Double? = nil
    ) -> Double {
        if let authoritativeContentWidth, authoritativeContentWidth > 0 {
            return authoritativeContentWidth
        }
        return max(measuredContentWidth, 1)
    }
}
