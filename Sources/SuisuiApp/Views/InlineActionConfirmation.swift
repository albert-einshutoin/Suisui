import SuisuiCore
import SwiftUI

/// Inline second step for actions that cannot be taken back from the same
/// surface (Secretary archive/discard, Pending Actions reject/approve-all).
/// It mirrors the inspector's inline destructive confirmation instead of a
/// modal dialog so keyboard and VoiceOver users stay in the surrounding
/// container. Callers pass already-localized strings.
struct InlineActionConfirmation: View {
    private enum Control: Hashable {
        case cancel
    }

    let title: String
    let message: String
    let details: [String]
    let confirmTitle: String
    let confirmSystemImage: String
    /// Localized hint for Cancel. Each dialog states what is kept, because a
    /// generic "Cancel <action>" format does not read naturally in Japanese.
    let cancelHint: String
    let isDestructive: Bool
    let accessibilityIdentifier: String
    let confirmAction: () -> Void
    let cancelAction: () -> Void

    @FocusState private var keyboardFocus: Control?
    @AccessibilityFocusState private var accessibilityFocus: Control?

    // Explicit because the private focus state would otherwise make the
    // memberwise initializer private to this file.
    init(
        title: String,
        message: String,
        details: [String] = [],
        confirmTitle: String,
        confirmSystemImage: String,
        cancelHint: String,
        isDestructive: Bool = true,
        accessibilityIdentifier: String,
        confirmAction: @escaping () -> Void,
        cancelAction: @escaping () -> Void
    ) {
        self.title = title
        self.message = message
        self.details = details
        self.confirmTitle = confirmTitle
        self.confirmSystemImage = confirmSystemImage
        self.cancelHint = cancelHint
        self.isDestructive = isDestructive
        self.accessibilityIdentifier = accessibilityIdentifier
        self.confirmAction = confirmAction
        self.cancelAction = cancelAction
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Label(
                title,
                systemImage: isDestructive ? "exclamationmark.triangle.fill" : "checkmark.seal"
            )
            .font(SuisuiTypography.sectionTitle)
            .foregroundStyle(isDestructive ? SuisuiTone.danger.color : Color.primary)
            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if !details.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(details.enumerated()), id: \.offset) { _, detail in
                        Text(verbatim: "• \(detail)")
                            .font(.body)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("\(accessibilityIdentifier)-details")
            }

            HStack(spacing: SuisuiSpacing.sm) {
                Button(role: .cancel, action: cancelAction) {
                    Text(verbatim: localizedDisplay("Cancel"))
                }
                .buttonStyle(.suisuiSecondary)
                .focused($keyboardFocus, equals: .cancel)
                .accessibilityFocused($accessibilityFocus, equals: .cancel)
                .accessibilityIdentifier("\(accessibilityIdentifier)-cancel")
                .accessibilityHint(cancelHint)
                Button(role: isDestructive ? .destructive : nil, action: confirmAction) {
                    Label(confirmTitle, systemImage: confirmSystemImage)
                }
                .buttonStyle(.suisuiPrimary)
                // VoiceOver reads the visible title ("Discard Draft" etc.);
                // the dialog title above supplies the context.
                .accessibilityIdentifier("\(accessibilityIdentifier)-confirm")
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(accessibilityIdentifier)
        .onAppear {
            // The trigger is usually a menu item that disappears with the menu.
            // Landing on Cancel keeps keyboard/VoiceOver users next to the new
            // controls, and the safe choice is the default one.
            Task { @MainActor in
                await Task.yield()
                keyboardFocus = .cancel
                accessibilityFocus = .cancel
            }
        }
    }
}

/// What the Secretary composer's Cancel button does for the current input.
/// Typed text is user work, so clearing it takes a second step; cancelling a
/// recording or a pending clarification with nothing typed stays one click.
enum VoiceComposerCancelBehavior: Equatable {
    /// Nothing to cancel: idle, no clarification, and no typed text.
    case unavailable
    /// Cancel immediately (no typed text would be lost).
    case immediate
    /// Ask before discarding typed text.
    case confirmDiscard

    init(
        phase: VoiceCapturePhase,
        hasClarification: Bool,
        draftText: String,
        clarificationAnswer: String
    ) {
        let typedText = hasClarification ? clarificationAnswer : draftText
        if !typedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self = .confirmDiscard
        } else if hasClarification || phase != .idle {
            self = .immediate
        } else {
            self = .unavailable
        }
    }
}

/// The open reschedule suggestions that "Approve all reschedules" would
/// approve, summarized for the confirmation step. Built from the same ordered
/// IDs the view model approves, so the preview and the action cannot diverge.
struct RescheduleApprovalPreview: Equatable {
    static let visibleTitleLimit = 5

    let count: Int
    let visibleTitles: [String]
    let hiddenCount: Int

    init(openSuggestionIDs: [String], titlesByID: [String: String]) {
        let titles = openSuggestionIDs.map { titlesByID[$0] ?? $0 }
        count = titles.count
        visibleTitles = Array(titles.prefix(Self.visibleTitleLimit))
        hiddenCount = max(titles.count - Self.visibleTitleLimit, 0)
    }

    init(openSuggestionIDs: [String], rows: [AssistantQueueReadModelRow]) {
        self.init(
            openSuggestionIDs: openSuggestionIDs,
            titlesByID: Dictionary(
                rows.map { ($0.id, $0.title) },
                uniquingKeysWith: { first, _ in first }
            )
        )
    }

    var details: [String] {
        hiddenCount > 0
            ? visibleTitles + [localizedDisplay("and %d more", hiddenCount)]
            : visibleTitles
    }
}
