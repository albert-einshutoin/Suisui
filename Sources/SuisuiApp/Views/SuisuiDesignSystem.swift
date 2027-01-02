import AppKit
import SuisuiCore
import SwiftUI

/// Shared layout and styling tokens for Suisui surfaces.
/// Views should consume these instead of hardcoding magic numbers so the
/// product can evolve without creating a second, inconsistent visual language.
enum SuisuiSpacing {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 24
}

enum SuisuiRadius {
    static let control: CGFloat = 10
    static let card: CGFloat = 16
}

/// Brand colors are adaptive NSColors rather than fixed RGB SwiftUI values.
/// This keeps the identity recognizable while preserving contrast in both
/// appearances and in higher-contrast system configurations.
enum SuisuiBrand {
    /// The water blue of the app icon: selection, links and icons.
    static let soloBlue = adaptiveColor(
        name: "Suisui.SoloBlue",
        light: NSColor(srgbRed: 0.04, green: 0.38, blue: 0.88, alpha: 1),
        dark: NSColor(srgbRed: 0.44, green: 0.71, blue: 1.00, alpha: 1)
    )

    /// Filled primary buttons keep white text in both appearances, so the dark
    /// fill is deeper than the dark accent used for text.
    static let soloFill = adaptiveColor(
        name: "Suisui.SoloFill",
        light: NSColor(srgbRed: 0.04, green: 0.38, blue: 0.88, alpha: 1),
        dark: NSColor(srgbRed: 0.13, green: 0.43, blue: 0.90, alpha: 1)
    )

    static let signalAmber = adaptiveColor(
        name: "Suisui.SignalAmber",
        light: NSColor(srgbRed: 0.75, green: 0.38, blue: 0.03, alpha: 1),
        dark: NSColor(srgbRed: 1.00, green: 0.69, blue: 0.27, alpha: 1)
    )

    fileprivate static let canvas = adaptiveColor(
        name: "Suisui.Canvas",
        light: NSColor(srgbRed: 0.945, green: 0.961, blue: 0.984, alpha: 1),
        dark: NSColor(srgbRed: 0.078, green: 0.090, blue: 0.114, alpha: 1)
    )

    fileprivate static let surface = adaptiveColor(
        name: "Suisui.Surface",
        light: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1),
        dark: NSColor(srgbRed: 0.122, green: 0.137, blue: 0.172, alpha: 1)
    )

    private static func adaptiveColor(name: String, light: NSColor, dark: NSColor) -> Color {
        let adaptive = NSColor(
            name: NSColor.Name(name),
            dynamicProvider: { appearance in
                appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            }
        )
        return Color(nsColor: adaptive)
    }
}

/// Text people act on starts at 15pt and supporting facts at 13pt. Nothing goes
/// below `.callout` (12pt), which is reserved for dense calendar labels.
enum SuisuiTypography {
    static let screenTitle: Font = .system(.largeTitle, design: .rounded, weight: .bold)
    static let cardTitle: Font = .system(.title, design: .rounded, weight: .semibold)
    static let sectionTitle: Font = .system(.title2, design: .rounded, weight: .semibold)
    static let body: Font = .title3
    static let metadata: Font = .body
    static let compactLabel: Font = .callout.weight(.medium)
}

/// Solid semantic surfaces. Native toolbar, Form, and inspector roots
/// intentionally continue to use their platform-provided materials.
enum SuisuiSurface {
    static let canvas: AnyShapeStyle = AnyShapeStyle(SuisuiBrand.canvas)
    static let groupedContent: AnyShapeStyle = AnyShapeStyle(SuisuiBrand.surface)
    /// Quiet fill for controls and rows that sit on a card.
    static let control: AnyShapeStyle = AnyShapeStyle(Color.primary.opacity(0.06))
    static let elevatedSelection: AnyShapeStyle = AnyShapeStyle(SuisuiBrand.soloBlue.opacity(0.12))
    static let assistantSignal: AnyShapeStyle = AnyShapeStyle(SuisuiBrand.soloBlue.opacity(0.08))
}

enum SuisuiBorder {
    static let subtle: Color = Color(nsColor: .separatorColor)
    static let selected: Color = SuisuiBrand.soloBlue.opacity(0.72)
    static let danger: Color = Color(nsColor: .systemRed)
}

/// Motion is opt-in. Callers must pass the accessibility environment value so
/// Reduce Motion disables decorative transitions instead of merely shortening
/// them to an almost-imperceptible animation.
enum SuisuiMotion {
    static let quick: Double = 0.12
    static let standard: Double = 0.20
    static let emphasis: Double = 0.32

    static func animation(duration: Double = standard, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: duration)
    }
}

/// Semantic status tones. Always route status coloring through this enum so
/// the same meaning renders the same color on every screen and in both themes.
enum SuisuiTone {
    case neutral
    /// General warning that needs user action. Signal Amber remains reserved
    /// for assistant guidance so ordinary settings problems cannot look like
    /// an AI recommendation.
    case caution
    case attention
    case danger
    case positive

    var color: Color {
        switch self {
        case .neutral:
            Color(nsColor: .secondaryLabelColor)
        case .caution:
            Color(nsColor: .systemOrange)
        case .attention:
            SuisuiBrand.signalAmber
        case .danger:
            SuisuiBorder.danger
        case .positive:
            Color(nsColor: .systemGreen)
        }
    }
}

/// A compact count/status badge, used for glanceable values such as
/// overdue counts in the menu bar summary.
struct SuisuiStatusChip: View {
    let text: String
    let tone: SuisuiTone

    var body: some View {
        Text(text)
            .font(SuisuiTypography.metadata.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(tone == .neutral ? AnyShapeStyle(.secondary) : AnyShapeStyle(tone.color))
            .padding(.horizontal, SuisuiSpacing.sm)
            .padding(.vertical, 2)
            .background(
                Capsule(style: .continuous)
                    .fill(tone == .neutral ? AnyShapeStyle(.quaternary.opacity(0.6)) : AnyShapeStyle(tone.color.opacity(0.14)))
            )
    }
}

// MARK: - Buttons

/// One button shape for the whole product: a filled capsule for the single main
/// action, a quiet capsule for everything else. Heights follow `controlSize`.
struct SuisuiButtonStyle: ButtonStyle {
    enum Prominence {
        case primary
        case secondary
    }

    let prominence: Prominence

    func makeBody(configuration: Configuration) -> some View {
        SuisuiButtonBody(configuration: configuration, prominence: prominence)
    }
}

extension ButtonStyle where Self == SuisuiButtonStyle {
    static var suisuiPrimary: SuisuiButtonStyle { SuisuiButtonStyle(prominence: .primary) }
    static var suisuiSecondary: SuisuiButtonStyle { SuisuiButtonStyle(prominence: .secondary) }
}

private struct SuisuiButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let prominence: SuisuiButtonStyle.Prominence
    @Environment(\.controlSize) private var controlSize
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(font.weight(prominence == .primary ? .semibold : .medium))
            .lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, height * 0.42)
            .frame(minWidth: height, minHeight: height)
            .background(fill, in: Capsule(style: .continuous))
            .overlay {
                if contrast == .increased {
                    Capsule(style: .continuous).stroke(foreground.opacity(0.6), lineWidth: 1)
                }
            }
            .opacity(isEnabled ? 1 : 0.42)
            .contentShape(Capsule(style: .continuous))
            .contentShape(.focusEffect, Capsule(style: .continuous))
            .onHover { isHovered = $0 }
    }

    private var height: CGFloat {
        switch controlSize {
        case .mini: 26
        case .small: 30
        case .large, .extraLarge: 44
        default: 36
        }
    }

    private var font: Font {
        switch controlSize {
        case .mini, .small: SuisuiTypography.metadata
        default: SuisuiTypography.body
        }
    }

    private var isDestructive: Bool { configuration.role == .destructive }

    private var foreground: Color {
        if prominence == .primary { return .white }
        return isDestructive ? SuisuiBorder.danger : .primary
    }

    private var fill: Color {
        let strength = configuration.isPressed ? 2.0 : (isHovered && isEnabled ? 1.5 : 1.0)
        switch prominence {
        case .primary:
            let base = isDestructive ? SuisuiBorder.danger : SuisuiBrand.soloFill
            return base.opacity(configuration.isPressed ? 0.78 : (isHovered ? 0.9 : 1))
        case .secondary:
            return (isDestructive ? SuisuiBorder.danger : .primary).opacity(0.07 * strength)
        }
    }
}

// MARK: - Surfaces

private struct SuisuiInsideCardKey: EnvironmentKey {
    static let defaultValue = false
}

private extension EnvironmentValues {
    var suisuiIsInsideCard: Bool {
        get { self[SuisuiInsideCardKey.self] }
        set { self[SuisuiInsideCardKey.self] = newValue }
    }
}

/// A card never sits inside another card. A nested request keeps its content
/// and drops the second frame, so screens cannot grow boxes within boxes.
private struct SuisuiCardModifier: ViewModifier {
    @Environment(\.suisuiIsInsideCard) private var isInsideCard
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        if isInsideCard {
            content
        } else {
            content
                .environment(\.suisuiIsInsideCard, true)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(SuisuiSpacing.lg)
                .background(
                    RoundedRectangle(cornerRadius: SuisuiRadius.card, style: .continuous)
                        .fill(SuisuiSurface.groupedContent)
                )
                .overlay {
                    if contrast == .increased {
                        RoundedRectangle(cornerRadius: SuisuiRadius.card, style: .continuous)
                            .stroke(SuisuiBorder.subtle, lineWidth: 1)
                    }
                }
        }
    }
}

private struct SuisuiAssistantSignalModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .environment(\.suisuiIsInsideCard, true)
            .padding(SuisuiSpacing.lg)
            .background(
                RoundedRectangle(cornerRadius: SuisuiRadius.card, style: .continuous)
                    .fill(SuisuiSurface.assistantSignal)
            )
            .overlay {
                if contrast == .increased {
                    RoundedRectangle(cornerRadius: SuisuiRadius.card, style: .continuous)
                        .stroke(SuisuiBorder.selected, lineWidth: 1)
                }
            }
            // The modifier adds no animation itself, but must stop inherited
            // decorative animation when the user has requested reduced motion.
            .transaction { transaction in
                if reduceMotion {
                    transaction.animation = nil
                }
            }
    }
}

// MARK: - Screens

/// Every screen starts the same way: one large title, one plain sentence, and
/// at most a few controls that drop below the title when the window is narrow.
struct SuisuiScreenHeader<Accessory: View>: View {
    let title: Text
    let subtitle: String?
    @ViewBuilder let accessory: Accessory

    init(
        _ title: LocalizedStringKey,
        subtitle: String? = nil,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() }
    ) {
        self.title = Text(title)
        self.subtitle = subtitle
        self.accessory = accessory()
    }

    /// For titles that are already in the reader's language, such as a date.
    init(
        verbatim title: String,
        subtitle: String? = nil,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() }
    ) {
        self.title = Text(verbatim: title)
        self.subtitle = subtitle
        self.accessory = accessory()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: SuisuiSpacing.lg) {
                heading.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: SuisuiSpacing.md)
                accessory
            }
            VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
                heading
                accessory
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 2) {
            title
                .font(SuisuiTypography.screenTitle)
                .accessibilityAddTraits(.isHeader)
            if let subtitle, !subtitle.isEmpty {
                Text(verbatim: subtitle)
                    .font(SuisuiTypography.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// One row of mutually exclusive choices: filters, periods and view modes.
/// The current choice is tinted rather than filled, so it never competes with
/// the screen's primary button. Scrolls sideways before it truncates.
struct SuisuiChoiceBar<Value: Hashable>: View {
    struct Choice {
        let value: Value
        let title: String
        let identifier: String
        var accessibilityValue: String?
    }

    let choices: [Choice]
    @Binding var selection: Value

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row
            ScrollView(.horizontal) { row }
                .scrollIndicators(.never)
        }
    }

    private var row: some View {
        HStack(spacing: SuisuiSpacing.xs) {
            ForEach(choices, id: \.value) { choice in
                let isSelected = choice.value == selection
                Button {
                    selection = choice.value
                } label: {
                    Text(verbatim: choice.title)
                        .font(.body.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? SuisuiBrand.soloBlue : Color(nsColor: .labelColor))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, SuisuiSpacing.md)
                        .frame(height: 32)
                        .background(
                            isSelected ? SuisuiBrand.soloBlue.opacity(0.14) : Color.clear,
                            in: Capsule()
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(choice.title)
                .accessibilityValue(choice.accessibilityValue ?? "")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier(choice.identifier)
            }
        }
    }
}

extension View {
    /// Standard inset card treatment for grouped content inside panels.
    func soloCard() -> some View {
        modifier(SuisuiCardModifier())
    }

    /// A breath of the brand colour, reserved for AI suggestions or assistant
    /// guidance. It is not a general-purpose warning card.
    func soloAssistantSignal() -> some View {
        modifier(SuisuiAssistantSignalModifier())
    }

    /// Keeps one page centred however wide the window grows, with the same side
    /// margins on every screen. Pass `spansRail` while a supporting column sits
    /// beside the main one, and `fillsWindow` for a calendar or a board, where
    /// every extra point shows more of the content.
    func suisuiPageColumn(spansRail: Bool = false, fillsWindow: Bool = false) -> some View {
        let width = fillsWindow
            ? CockpitLayoutPolicy.canvasWidth
            : CockpitLayoutPolicy.pageColumnWidth(spansRail: spansRail)
        return padding(.horizontal, SuisuiSpacing.xl)
            .frame(
                maxWidth: CGFloat(width) + SuisuiSpacing.xl * 2,
                alignment: .topLeading
            )
            .frame(maxWidth: .infinity, alignment: .top)
    }

    /// Product defaults for the content area: readable text, quiet buttons and
    /// the water-tinted canvas.
    func suisuiContentDefaults() -> some View {
        font(SuisuiTypography.body)
            .buttonStyle(.suisuiSecondary)
            .menuStyle(.button)
            .tint(SuisuiBrand.soloBlue)
            .background(SuisuiSurface.canvas)
    }
}
