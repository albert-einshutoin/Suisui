import Foundation
import SuisuiCore
import SwiftUI

/// A macOS work surface for one voice-task conversation. This view composes
/// presentation and input controls; task resolution, approval, and execution
/// remain in Core/Assistant Queue so the workspace cannot create a shadow path.
struct VoiceTaskConversationWorkspaceView: View {
    @ObservedObject var viewModel: VoiceCaptureViewModel
    let scope: VoiceTaskConversationWorkspacePresentation.Scope
    let onOpenAssistantQueue: () -> Void
    let onPauseSession: () -> Void
    let onResumeSession: () -> Void
    let onArchiveSession: () -> Void
    @Environment(\.cockpitAuthoritativeContentWidth) private var authoritativeContentWidth

    init(
        viewModel: VoiceCaptureViewModel,
        scope: VoiceTaskConversationWorkspacePresentation.Scope = .init(),
        onOpenAssistantQueue: @escaping () -> Void = {},
        onPauseSession: @escaping () -> Void = {},
        onResumeSession: @escaping () -> Void = {},
        onArchiveSession: @escaping () -> Void = {}
    ) {
        self.viewModel = viewModel
        self.scope = scope
        self.onOpenAssistantQueue = onOpenAssistantQueue
        self.onPauseSession = onPauseSession
        self.onResumeSession = onResumeSession
        self.onArchiveSession = onArchiveSession
    }

    var body: some View {
        GeometryReader { proxy in
            let layoutWidth = CockpitSplitLayout.layoutWidth(measuredWidth: proxy.size.width, authoritativeContentWidth: authoritativeContentWidth)
            let layout = VoiceTaskConversationWorkspaceLayout(
                measuredWidth: proxy.size.width,
                authoritativeContentWidth: authoritativeContentWidth
            )
            let understandingWidth = CockpitSplitLayout.railWidth(
                for: .voiceConversation,
                contentWidth: layoutWidth
            )
            let presentation = currentPresentation
            VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
                VoiceTaskConversationWorkspaceHeader(
                    presentation: presentation,
                    onPauseSession: onPauseSession,
                    onResumeSession: onResumeSession,
                    onArchiveSession: onArchiveSession
                )

                ScrollView {
                    Group {
                        switch layout {
                        case .regular:
                            HStack(alignment: .top, spacing: SuisuiSpacing.md) {
                                conversationColumn(presentation)
                                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
                                if presentation.hasUnderstanding {
                                    VoiceTaskConversationUnderstandingView(
                                        presentation: presentation,
                                        isCompact: false,
                                        onOpenAssistantQueue: onOpenAssistantQueue
                                    )
                                    .cockpitSplitSecondaryRail(width: understandingWidth)
                                }
                            }
                            .frame(width: max(layoutWidth - CGFloat(SuisuiSpacing.lg) * 2, 1), alignment: .topLeading)
                        case .compact:
                            VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
                                conversationColumn(presentation)
                                if presentation.hasUnderstanding {
                                    VoiceTaskConversationUnderstandingView(
                                        presentation: presentation,
                                        isCompact: true,
                                        onOpenAssistantQueue: onOpenAssistantQueue
                                    )
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                VoiceTaskConversationComposer(viewModel: viewModel)
            }
            .padding(SuisuiSpacing.lg)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        // Keep structural proof on a leaf heading. Container identifiers are
        // absorbed by SwiftUI descendants and disappear from AX marker waits.
        .accessibilityElement(children: .contain)
        .onAppear {
            viewModel.refreshConversationWorkspaceCloseout()
        }
        .onDisappear {
            viewModel.releaseTemporaryRecordingResources()
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: .suisuiProjectBoardDidChange
            )
        ) { _ in
            viewModel.refreshConversationWorkspaceCloseout()
        }
    }

    @ViewBuilder
    private func conversationColumn(
        _ presentation: VoiceTaskConversationWorkspacePresentation
    ) -> some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
            VoiceTaskConversationTurnList(
                presentation: presentation,
                onLoadEarlier: viewModel.loadEarlierConversationTurns
            )
            if !viewModel.conversationWorkspaceLocalAnswerItems.isEmpty {
                VoiceTaskConversationLocalAnswer(
                    items: viewModel.conversationWorkspaceLocalAnswerItems
                )
            }
            if let clarification = presentation.clarification {
                VoiceTaskConversationClarification(
                    clarification: clarification,
                    onCancel: viewModel.cancelClarification
                )
            }
            if !presentation.closeout.isEmpty {
                VoiceTaskConversationCloseout(closeout: presentation.closeout)
            }
        }
    }

    private var currentPresentation: VoiceTaskConversationWorkspacePresentation {
        let current = VoiceTaskConversationWorkspacePresentation.make(
            phase: viewModel.phase,
            scope: viewModel.conversationWorkspaceScope == .init()
                ? scope
                : viewModel.conversationWorkspaceScope,
            confirmedTranscript: viewModel.draft.normalizedText,
            clarificationQuestion: viewModel.clarificationQuestion,
            planningResponse: viewModel.planningResponse,
            assistantQueueItem: viewModel.assistantQueueItem,
            resolvedTarget:
                viewModel.conversationWorkspaceResolvedTarget,
            factCandidates:
                viewModel.conversationWorkspaceFactCandidates,
            closeout: viewModel.conversationWorkspaceCloseout
        )
        return VoiceTaskConversationWorkspacePresentation(
            scope: current.scope,
            sessionState:
                viewModel.conversationWorkspaceSessionState
                ?? current.sessionState,
            turns: viewModel.conversationWorkspaceTurns.isEmpty
                ? current.turns
                : viewModel.conversationWorkspaceTurns,
            turnListState: viewModel.conversationWorkspaceTurns.isEmpty
                ? current.turnListState
                : viewModel.conversationWorkspaceTurnListState,
            clarification: current.clarification,
            resolvedTarget: current.resolvedTarget,
            proposal: current.proposal,
            factCandidates: current.factCandidates,
            queueHandoff: current.queueHandoff,
            closeout: current.closeout
        )
    }
}

private struct VoiceTaskConversationLocalAnswer: View {
    let items: [VoiceTaskConversationAnswerItem]

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Label("Task list", systemImage: "checklist")
                .font(.headline)
            ForEach(items, id: \.id) { item in
                Text(verbatim: item.label)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .soloCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voice-conversation-task-list-answer")
    }
}

private enum VoiceTaskConversationWorkspaceLayout {
    case compact
    case regular

    init(measuredWidth: CGFloat, authoritativeContentWidth: Double?) {
        self = CockpitSplitLayout.presentsSplitRail(
            measuredWidth: measuredWidth,
            authoritativeContentWidth: authoritativeContentWidth
        ) ? .regular : .compact
    }
}

private struct VoiceTaskConversationWorkspaceHeader: View {
    let presentation: VoiceTaskConversationWorkspacePresentation
    let onPauseSession: () -> Void
    let onResumeSession: () -> Void
    let onArchiveSession: () -> Void
    @State private var isConfirmingArchive = false

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            sessionRow
            if isConfirmingArchive && presentation.sessionState != .archived {
                InlineActionConfirmation(
                    title: localizedDisplay("Archive this session?"),
                    message: localizedDisplay(
                        "Archived sessions can't be resumed from the Secretary. Tasks, Projects, and pending actions it already created are kept."
                    ),
                    confirmTitle: localizedDisplay("Archive session"),
                    confirmSystemImage: "archivebox",
                    cancelHint: localizedDisplay("Closes this confirmation without archiving the session."),
                    accessibilityIdentifier: "voice-conversation-archive-confirmation",
                    confirmAction: {
                        isConfirmingArchive = false
                        onArchiveSession()
                    },
                    cancelAction: { isConfirmingArchive = false }
                )
            }
        }
    }

    private var title: String {
        presentation.scope.isGeneral
            ? localizedDisplay("Secretary")
            : presentation.scope.sessionTitle
    }

    private var sessionRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: SuisuiSpacing.sm) {
            Label(title, systemImage: presentation.sessionState.systemImage)
                .font(.headline)
                .accessibilityLabel("Voice conversation session")
                .accessibilityValue(presentation.scope.accessibilityValue)
            Text(presentation.sessionState.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityLabel("Session state")
                .accessibilityValue(presentation.sessionState.title)
            if let message = presentation.sessionState.blockedMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(SuisuiTone.attention.color)
                    .lineLimit(2)
                    .accessibilityIdentifier("voice-conversation-blocked")
            }
            Spacer(minLength: SuisuiSpacing.sm)
            Menu {
                if presentation.sessionState == .paused {
                    Button("Resume session", action: onResumeSession)
                } else if presentation.sessionState != .archived {
                    Button("Pause session", action: onPauseSession)
                }
                if presentation.sessionState != .archived {
                    Button("Archive session", role: .destructive) {
                        isConfirmingArchive = true
                    }
                    .accessibilityHint("Asks for confirmation before archiving this session.")
                }
            } label: {
                Label("Session actions", systemImage: "ellipsis.circle")
            }
            .accessibilityIdentifier("voice-conversation-session-actions")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voice-conversation-scope")
    }
}

private struct VoiceTaskConversationTurnList: View {
    let presentation: VoiceTaskConversationWorkspacePresentation
    let onLoadEarlier: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Label("Conversation", systemImage: "text.bubble")
                .font(.headline)
                .accessibilityIdentifier("voice-conversation-workspace")
            switch presentation.turnListState {
            case .empty:
                ContentUnavailableView(
                    "Start a conversation",
                    systemImage: "mic",
                    description: Text("Record or type a request. Your confirmed text appears here."))
                    .frame(maxWidth: .infinity)
            case .loaded(let hasMore):
                turns
                if hasMore {
                    Button("Load earlier turns", action: onLoadEarlier)
                        .accessibilityHint("Loads older confirmed conversation turns.")
                }
            case .loadingMore:
                turns
                ProgressView("Loading earlier turns")
            case .failed(let message):
                turns
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(SuisuiTone.attention.color)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .soloCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voice-conversation-turn-list")
    }

    @ViewBuilder
    private var turns: some View {
        ForEach(presentation.turns) { turn in
            VStack(alignment: .leading, spacing: 2) {
                Text(turn.author.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(verbatim: turn.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(turn.author.label)
        }
    }
}

private struct VoiceTaskConversationClarification: View {
    let clarification: VoiceTaskConversationWorkspacePresentation.Clarification
    let onCancel: () -> Void
    @AccessibilityFocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Label("One clarification needed", systemImage: "questionmark.circle")
                .font(.headline)
            Text(verbatim: clarification.prompt)
                .fixedSize(horizontal: false, vertical: true)
            Button("Cancel clarification", action: onCancel)
                .accessibilityHint("Cancels this question without changing Tasks or Projects.")
        }
        .soloCard()
        .accessibilityFocused($isFocused)
        .onAppear { isFocused = true }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voice-conversation-clarification")
    }
}

private struct VoiceTaskConversationComposer: View {
    @ObservedObject var viewModel: VoiceCaptureViewModel
    @State private var clarificationAnswer = ""
    @State private var isConfirmingDiscard = false

    private var cancelBehavior: VoiceComposerCancelBehavior {
        VoiceComposerCancelBehavior(
            phase: viewModel.phase,
            hasClarification: viewModel.clarificationQuestion != nil,
            draftText: viewModel.draft.text,
            clarificationAnswer: clarificationAnswer
        )
    }

    private var isRecording: Bool {
        if case .recording = viewModel.phase { return true }
        return false
    }

    private var isTranscribing: Bool {
        if case .transcribing = viewModel.phase { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            if isRecording || isTranscribing {
                HStack(spacing: SuisuiSpacing.sm) {
                    VoiceInputLevelMeter(
                        meter: viewModel.inputLevelMeter,
                        accessibilityIdentifier: "voice-conversation-input-level-meter"
                    )
                    Label(
                        isRecording ? "Recording" : "Transcribing",
                        systemImage: isRecording ? "mic.fill" : "waveform"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("voice-conversation-recording-status")
            }

            if viewModel.isConversationReadoutPlaying {
                Button {
                    viewModel.stopConversationReadout()
                } label: {
                    Label("Stop speaking", systemImage: "stop.circle")
                }
                .accessibilityHint("Stops the short voice response without changing the reviewed proposal.")
                .accessibilityIdentifier("voice-conversation-stop-readout")
            }

            if let error = viewModel.conversationReadoutError {
                Label(
                    localizedDisplay("Audio unavailable: %@", error),
                    systemImage: "speaker.slash"
                )
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("voice-conversation-readout-error")
            }

            TextField(
                viewModel.clarificationQuestion == nil
                    ? localizedDisplay("Type a voice task request")
                    : localizedDisplay("Answer the clarification"),
                text: Binding(
                    get: {
                        viewModel.clarificationQuestion == nil
                            ? viewModel.draft.text
                            : clarificationAnswer
                    },
                    set: { value in
                        if viewModel.clarificationQuestion == nil {
                            viewModel.updateDraftText(value)
                        } else {
                            if viewModel.phase == .recording || viewModel.phase == .transcribing {
                                viewModel.cancelCurrentVoiceInput()
                            }
                            clarificationAnswer = value
                        }
                    }
                ),
                axis: .vertical
            )
            .lineLimit(3...6)
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("Voice task request")
            .accessibilityIdentifier("voice-conversation-input")

            HStack {
                Button {
                    Task {
                        if isRecording {
                            await viewModel.stopRecording(outputURL: recordingOutputURL())
                        } else {
                            await viewModel.startRecording()
                        }
                    }
                } label: {
                    Label(isRecording ? "Stop recording" : "Record", systemImage: isRecording ? "stop.fill" : "mic.fill")
                }
                .accessibilityLabel(isRecording ? "Stop recording" : "Record voice task")

                Button("Cancel") {
                    switch cancelBehavior {
                    case .confirmDiscard:
                        isConfirmingDiscard = true
                    case .immediate:
                        cancelComposerInput()
                    case .unavailable:
                        break
                    }
                }
                .disabled(cancelBehavior == .unavailable || isConfirmingDiscard)
                .accessibilityIdentifier("voice-conversation-cancel")
                Spacer()
                Button {
                    Task {
                        if viewModel.clarificationQuestion != nil {
                            let answer = clarificationAnswer
                            clarificationAnswer = ""
                            await viewModel.submitClarificationAnswer(answer)
                        } else {
                            await viewModel.generatePlan()
                        }
                    }
                } label: {
                    Label(
                        viewModel.clarificationQuestion == nil
                            ? "Send for review"
                            : "Answer clarification",
                        systemImage: "paperplane"
                    )
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    viewModel.clarificationQuestion == nil
                        ? !viewModel.canGeneratePlan
                        : clarificationAnswer
                            .trimmingCharacters(
                                in: .whitespacesAndNewlines
                            )
                            .isEmpty
                )
                .accessibilityHint("Creates an approval-gated proposal. It does not run changes.")
                .accessibilityIdentifier(
                    viewModel.clarificationQuestion == nil
                        ? "voice-conversation-send-review"
                        : "voice-conversation-submit-clarification"
                )
            }

            if isConfirmingDiscard {
                InlineActionConfirmation(
                    title: localizedDisplay("Discard this draft?"),
                    message: localizedDisplay(
                        "This clears the text you typed. Tasks and Projects are not changed."
                    ),
                    confirmTitle: localizedDisplay("Discard Draft"),
                    confirmSystemImage: "trash",
                    cancelHint: localizedDisplay("Closes this confirmation and keeps the draft."),
                    accessibilityIdentifier: "voice-conversation-discard-confirmation",
                    confirmAction: {
                        isConfirmingDiscard = false
                        cancelComposerInput()
                    },
                    cancelAction: { isConfirmingDiscard = false }
                )
            }
        }
        .soloCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voice-conversation-composer")
        .onChange(of: cancelBehavior) { _, behavior in
            // Nothing typed is left to lose (e.g. the text was cleared or
            // sent), so a stale confirmation must not linger.
            if behavior != .confirmDiscard {
                isConfirmingDiscard = false
            }
        }
    }

    /// The composer's original Cancel effect; the confirmation only gates it.
    private func cancelComposerInput() {
        if viewModel.clarificationQuestion != nil {
            viewModel.cancelClarification()
        } else {
            viewModel.cancelCurrentVoiceInput()
        }
        clarificationAnswer = ""
        viewModel.updateDraftText("")
    }

    private func recordingOutputURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("suisui-conversation-\(UUID().uuidString).m4a")
    }
}

private struct VoiceTaskConversationCloseout: View {
    let closeout: VoiceTaskConversationWorkspacePresentation.Closeout

    var body: some View {
        HStack(spacing: SuisuiSpacing.sm) {
            closeoutValue(
                String(localized: "Created"),
                closeout.createdCount,
                icon: "plus.circle"
            )
            closeoutValue(
                String(localized: "Changed"),
                closeout.changedCount,
                icon: "pencil.circle"
            )
            closeoutValue(
                String(localized: "Pending"),
                closeout.pendingCount,
                icon: "clock"
            )
            closeoutValue(
                String(localized: "Unresolved"),
                closeout.unresolvedCount,
                icon: "questionmark.circle"
            )
        }
        .font(.caption)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("voice-conversation-closeout")
    }

    private func closeoutValue(_ title: String, _ count: Int, icon: String) -> some View {
        Label("\(title): \(count)", systemImage: icon)
    }
}
