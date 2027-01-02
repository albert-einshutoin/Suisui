import SuisuiCore
import SwiftUI

/// How the request was understood. It stays folded because the reply already
/// says what will happen; this is for checking why. It renders only typed
/// presentation data and is never a provider-output viewer.
struct VoiceTaskConversationUnderstandingView: View {
    let presentation: VoiceTaskConversationWorkspacePresentation

    var body: some View {
        DisclosureGroup {
            understandingContent
                .padding(.top, SuisuiSpacing.sm)
        } label: {
            Label("Understanding", systemImage: "text.magnifyingglass")
                // Keep the marker on the label so native AX traversal can
                // climb to the disclosure control's real AXPress action.
                .accessibilityIdentifier("voice-conversation-understanding-disclosure")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .soloCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voice-conversation-understanding")
    }

    @ViewBuilder
    private var understandingContent: some View {
        if let target = presentation.resolvedTarget {
            VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
                Text("Resolved target")
                    .font(SuisuiTypography.compactLabel)
                    .foregroundStyle(.secondary)
                Text(verbatim: target.title)
                    .font(.title3)
                Text(verbatim: target.reason)
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("voice-conversation-resolved-target")
            .accessibilityLabel("Resolved target")
            .accessibilityValue("\(target.title). \(target.reason)")
        }

        if !presentation.factCandidates.isEmpty {
            VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
                Text("Fact candidates")
                    .font(SuisuiTypography.compactLabel)
                    .foregroundStyle(.secondary)
                ForEach(presentation.factCandidates) { fact in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: fact.preview)
                            .font(.body)
                        Text("\(fact.stateLabel) · \(fact.sourceLabel)")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Fact candidate")
                    .accessibilityValue("\(fact.preview). \(fact.stateLabel). \(fact.sourceLabel)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("voice-conversation-fact-candidates")
        }
    }
}
