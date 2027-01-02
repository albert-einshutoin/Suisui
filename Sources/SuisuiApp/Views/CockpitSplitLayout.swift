import SuisuiCore
import SwiftUI

/// AppKit-backed detail content width for cockpit split decisions. Nil when the
/// board window has not published a width yet (first layout / non-board hosts).
private struct CockpitAuthoritativeContentWidthKey: EnvironmentKey {
    static let defaultValue: Double? = nil
}

extension EnvironmentValues {
    var cockpitAuthoritativeContentWidth: Double? {
        get { self[CockpitAuthoritativeContentWidthKey.self] }
        set { self[CockpitAuthoritativeContentWidthKey.self] = newValue }
    }

    /// The shape a screen should take. Before the window has reported a width,
    /// assume the standard window rather than flashing the narrow layout.
    var suisuiWidthClass: CockpitLayoutPolicy.WidthClass {
        CockpitLayoutPolicy.widthClass(
            contentWidth: cockpitAuthoritativeContentWidth ?? CockpitLayoutPolicy.standardWindowWidth
        )
    }
}

enum CockpitSplitLayout {
    /// Resolve split vs stack using authoritative window content when present.
    static func presentsSplitRail(
        measuredWidth: CGFloat,
        authoritativeContentWidth: Double?
    ) -> Bool {
        CockpitLayoutPolicy.presentsSplitRail(
            measuredContentWidth: Double(measuredWidth),
            authoritativeContentWidth: authoritativeContentWidth
        )
    }

    static func layoutWidth(
        measuredWidth: CGFloat,
        authoritativeContentWidth: Double?
    ) -> CGFloat {
        CGFloat(
            CockpitLayoutPolicy.layoutContentWidth(
                measuredContentWidth: Double(measuredWidth),
                authoritativeContentWidth: authoritativeContentWidth
            )
        )
    }
}

extension View {
    /// Holds a split row inside the column it is offered. `layoutWidth` comes from
    /// the window and ignores desk padding, tab frames and legacy scrollers, so
    /// it may only cap the row; as a fixed width it pushes the rail off-screen.
    func cockpitSplitRow(maxWidth: CGFloat) -> some View {
        frame(minWidth: 0, maxWidth: maxWidth, alignment: .topLeading)
    }

    /// Primary column beside a fixed-width rail: compress under temporary
    /// under-measure without pushing the rail off-screen.
    func cockpitSplitPrimaryColumn() -> some View {
        frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Keep the secondary rail's intrinsic width winning over expansive primary children.
    func cockpitSplitSecondaryRail(width: CGFloat) -> some View {
        frame(width: width, alignment: .topLeading)
            .layoutPriority(1)
    }
}

/// One scrolling page with a supporting column: beside the main one while there
/// is room, underneath it otherwise. Both shapes share one view tree, so open
/// menus, text fields and the scroll position survive a live resize.
struct CockpitPage<Main: View, Rail: View>: View {
    /// False when the host already placed this page inside its own column.
    var ownsPageColumn = true
    @ViewBuilder let main: Main
    @ViewBuilder let rail: Rail
    @Environment(\.cockpitAuthoritativeContentWidth) private var authoritativeContentWidth

    var body: some View {
        GeometryReader { proxy in
            let layoutWidth = CockpitSplitLayout.layoutWidth(
                measuredWidth: max(proxy.size.width, 1),
                authoritativeContentWidth: authoritativeContentWidth
            )
            let isWide = CockpitLayoutPolicy.presentsSplitRail(
                contentWidth: Double(min(layoutWidth, proxy.size.width))
            )
            let layout: AnyLayout = isWide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: CGFloat(CockpitLayoutPolicy.splitSpacing)))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: SuisuiSpacing.lg))
            ScrollView(.vertical) {
                layout {
                    VStack(alignment: .leading, spacing: SuisuiSpacing.lg) { main }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: SuisuiSpacing.lg) { rail }
                        .frame(width: isWide ? CGFloat(CockpitLayoutPolicy.railWidth) : nil, alignment: .topLeading)
                }
                .modifier(CockpitPageColumn(isEnabled: ownsPageColumn, spansRail: isWide))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct CockpitPageColumn: ViewModifier {
    let isEnabled: Bool
    let spansRail: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .padding(.vertical, SuisuiSpacing.xl)
                .suisuiPageColumn(spansRail: spansRail)
        } else {
            content.padding(.bottom, SuisuiSpacing.xl)
        }
    }
}
