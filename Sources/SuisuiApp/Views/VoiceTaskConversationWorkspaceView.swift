import Foundation
import SuisuiCore
import SwiftUI

/// A macOS work surface for one voice-task conversation. This view composes
/// presentation and input controls; task resolution, approval, and execution
/// remain in Core/Assistant Queue so the workspace cannot create a shadow path.
struct VoiceTaskConversationWorkspaceView: View {
    @ObservedObject var viewModel: VoiceCaptureViewModel
    let scope: VoiceTaskConversationWorkspacePresentation.Scope
    let onOpenAssistantQueue: (String) -> Void
    let onPauseSession: () -> Void
    let onResumeSession: () -> Void
    let onArchiveSession: () -> Void

    init(
        viewModel: VoiceCaptureViewModel,
        scope: VoiceTaskConversationWorkspacePresentation.Scope = .init(),
        onOpenAssistantQueue: @escaping (String) -> Void = { _ in },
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
        let presentation = currentPresentation
        VStack(alignment: .leading, spacing: 0) {
            VoiceTaskConversationWorkspaceHeader(
                presentation: presentation,
                onPauseSession: onPauseSession,
                onResumeSession: onResumeSession,
                onArchiveSession: onArchiveSession
            )
            .padding(.top, SuisuiSpacing.xl)
            .padding(.bottom, SuisuiSpacing.md)
            .suisuiPageColumn()

            if isStartingOut(presentation) {
                ViewThatFits(in: .vertical) {
                    VoiceTaskConversationWelcome(onChoose: viewModel.write)
                        .frame(maxHeight: .infinity)
                    ScrollView {
                        VoiceTaskConversationWelcome(onChoose: viewModel.write)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { page in
                    ScrollView {
                        conversation(presentation)
                            .padding(.vertical, SuisuiSpacing.sm)
                            .suisuiPageColumn()
                    }
                    .defaultScrollAnchor(.bottom)
                    // A reply is read from its first line, so the request it
                    // belongs to goes to the top however long the reply is.
                    .onChange(of: viewModel.exchanges.last?.id) { _, id in
                        guard let id else { return }
                        page.scrollTo(id, anchor: .top)
                    }
                }
            }

            VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                if let unansweredFailure {
                    VoiceTaskConversationBlocked(
                        message: unansweredFailure,
                        offersSettings: viewModel.currentRecovery == .openSettings
                    )
                }
                VoiceTaskConversationComposer(viewModel: viewModel)
            }
            .padding(.top, SuisuiSpacing.sm)
            .padding(.bottom, SuisuiSpacing.lg)
            .suisuiPageColumn()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

    private func conversation(
        _ presentation: VoiceTaskConversationWorkspacePresentation
    ) -> some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
            VoiceTaskConversationTurnList(
                viewModel: viewModel,
                onOpenReview: onOpenAssistantQueue
            )
            if presentation.hasUnderstanding {
                VoiceTaskConversationUnderstandingView(presentation: presentation)
            }
            if let clarification = presentation.clarification {
                VoiceTaskConversationClarification(
                    clarification: clarification,
                    onCancel: viewModel.cancelClarification
                )
            }
            VoiceTaskConversationCloseout(closeout: presentation.closeout)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// Nothing has been said or prepared yet, so the page can offer a start
    /// instead of an empty conversation.
    private func isStartingOut(
        _ presentation: VoiceTaskConversationWorkspacePresentation
    ) -> Bool {
        viewModel.exchanges.isEmpty
            && viewModel.pendingExchange == nil
            && viewModel.conversationWorkspaceTurnListState == .empty
            && presentation.clarification == nil
    }

    /// A failure that no reply in the conversation already tells, such as a
    /// microphone that could not start.
    private var unansweredFailure: String? {
        guard case .failed(let message) = viewModel.phase else { return nil }
        if case .failed(message, _) = viewModel.exchanges.last?.reply { return nil }
        return message
    }

    private var currentPresentation: VoiceTaskConversationWorkspacePresentation {
        let current = VoiceTaskConversationWorkspacePresentation(
            phase: viewModel.phase,
            scope: viewModel.conversationWorkspaceScope == .init()
                ? scope
                : viewModel.conversationWorkspaceScope,
            clarificationQuestion: viewModel.clarificationQuestion,
            resolvedTarget:
                viewModel.conversationWorkspaceResolvedTarget,
            factCandidates:
                viewModel.conversationWorkspaceFactCandidates,
            closeout: viewModel.conversationWorkspaceCloseout
        )
        guard let sessionState = viewModel.conversationWorkspaceSessionState else { return current }
        return VoiceTaskConversationWorkspacePresentation(
            scope: current.scope,
            sessionState: sessionState,
            clarification: current.clarification,
            resolvedTarget: current.resolvedTarget,
            factCandidates: current.factCandidates,
            closeout: current.closeout
        )
    }
}

private struct VoiceTaskConversationBlocked: View {
    let message: String
    let offersSettings: Bool
    @Environment(\.secretaryReplyActions) private var actions

    var body: some View {
        HStack(spacing: SuisuiSpacing.md) {
            Label(localizedSettingsDisplay(message), systemImage: "exclamationmark.triangle")
                .foregroundStyle(SuisuiTone.attention.color)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("voice-conversation-blocked")
            if offersSettings, let actions {
                Spacer(minLength: 0)
                Button("Open Settings", action: actions.openSettings)
                    .buttonStyle(.suisuiSecondary)
                    .fixedSize()
            }
        }
    }
}

private struct SuisuiCloseConversationKey: EnvironmentKey {
    static let defaultValue: (@MainActor () -> Void)? = nil
}

extension EnvironmentValues {
    /// Present only where the conversation is a panel that can be closed.
    var suisuiCloseConversation: (@MainActor () -> Void)? {
        get { self[SuisuiCloseConversationKey.self] }
        set { self[SuisuiCloseConversationKey.self] = newValue }
    }
}

struct ConversationCloseButton: View {
    @Environment(\.suisuiCloseConversation) private var close

    var body: some View {
        if let close {
            Button(action: close) {
                Label("Close", systemImage: "xmark")
                    .labelStyle(.iconOnly)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .keyboardShortcut(.cancelAction)
            .help("Close the conversation")
            .accessibilityLabel("Close the conversation")
            .accessibilityIdentifier("conversation-close")
        }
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

    private var title: LocalizedStringKey {
        presentation.scope.isGeneral
            ? "Secretary"
            : "\(presentation.scope.sessionTitle)"
    }

    /// The conversation itself says what is being worked on. Only a conversation
    /// that cannot continue as it is needs a line up here.
    private var subtitle: String? {
        switch presentation.sessionState {
        case .paused, .archived: presentation.sessionState.title
        default: nil
        }
    }

    private var sessionRow: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            // One line at every width: a long project name gives way, so the
            // close button never leaves the corner.
            HStack(spacing: SuisuiSpacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(SuisuiTypography.cardTitle)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle {
                        Text(verbatim: subtitle)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: SuisuiSpacing.md)
                sessionMenu
                ConversationCloseButton()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Voice conversation session")
        .accessibilityValue(presentation.scope.accessibilityValue)
        .accessibilityIdentifier("voice-conversation-scope")
    }

    @ViewBuilder
    private var sessionMenu: some View {
        if presentation.sessionState != .archived {
            Menu {
                if presentation.sessionState == .paused {
                    Button("Resume session", action: onResumeSession)
                } else {
                    Button("Pause session", action: onPauseSession)
                }
                Divider()
                Button("Archive session", role: .destructive) {
                    isConfirmingArchive = true
                }
                .accessibilityHint("Asks for confirmation before archiving this session.")
            } label: {
                Text("More")
            }
            .fixedSize()
            .accessibilityLabel("Session actions")
            .accessibilityIdentifier("voice-conversation-session-actions")
        }
    }
}

private struct VoiceTaskConversationTurnList: View {
    @ObservedObject var viewModel: VoiceCaptureViewModel
    let onOpenReview: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.lg) {
            earlier
            ForEach(viewModel.exchanges) { exchange in
                view(of: exchange)
            }
            if let pending = viewModel.pendingExchange {
                view(of: pending).id(pending.id)
            }
            if viewModel.isPreparingReply {
                HStack(spacing: SuisuiSpacing.sm) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Thinking…")
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("voice-conversation-preparing")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Conversation")
        .accessibilityIdentifier("voice-conversation-turn-list")
    }

    private func view(of exchange: SecretaryExchange) -> some View {
        SecretaryExchangeView(
            exchange: exchange,
            isLatest: viewModel.pendingExchange == nil && viewModel.exchanges.last?.id == exchange.id,
            onOpenReview: onOpenReview,
            onTryAgain: { Task { await viewModel.tryAgain(exchange) } },
            onRewrite: { viewModel.rewrite(exchange) }
        )
    }

    @ViewBuilder
    private var earlier: some View {
        switch viewModel.conversationWorkspaceTurnListState {
        case .loaded(hasMore: true):
            Button("Load earlier turns", action: viewModel.loadEarlierConversationTurns)
                .frame(maxWidth: .infinity)
                .accessibilityHint("Loads older confirmed conversation turns.")
        case .loadingMore:
            ProgressView("Loading earlier turns")
                .frame(maxWidth: .infinity)
        case .failed(let message):
            Label(localizedSettingsDisplay(message), systemImage: "exclamationmark.triangle")
                .foregroundStyle(SuisuiTone.attention.color)
        case .empty, .loaded:
            EmptyView()
        }
        let requests = viewModel.earlierRequests
        if !requests.isEmpty {
            VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
                ForEach(requests) { request in
                    SecretaryBubble(speaker: .person, text: request.text)
                }
            }
            Text("Asked earlier. Replies are not saved.")
                .font(SuisuiTypography.compactLabel)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }
}

/// The first thing a person sees here: one question and a few ways to begin.
/// Choosing an example only fills the field below; nothing is sent.
private struct VoiceTaskConversationWelcome: View {
    let onChoose: (String) -> Void

    /// All three work without an AI provider, so the first try never fails.
    /// `ConversationWithoutProviderTests` holds them to that in both languages.
    private var examples: [String] {
        [
            localizedDisplay("Plan my day"),
            localizedDisplay("Show me what is overdue"),
            localizedDisplay("Add a task to see the dentist on Friday at 3 PM"),
        ]
    }

    var body: some View {
        VStack(spacing: SuisuiSpacing.xl) {
            VStack(spacing: SuisuiSpacing.sm) {
                Text("What shall I do for you?")
                    .font(SuisuiTypography.screenTitle)
                    .accessibilityAddTraits(.isHeader)
                Text("Say it or type it in your own words.")
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: SuisuiSpacing.sm) {
                ForEach(Array(examples.enumerated()), id: \.offset) { index, example in
                    Button(example) { onChoose(example) }
                        .controlSize(.large)
                        .accessibilityHint("Puts this text in the field below. Nothing is sent.")
                        .accessibilityIdentifier("voice-conversation-example-\(index + 1)")
                }
            }
        }
        .multilineTextAlignment(.center)
        .padding(SuisuiSpacing.xl)
        .frame(maxWidth: .infinity)
    }
}

private struct VoiceTaskConversationClarification: View {
    let clarification: VoiceTaskConversationWorkspacePresentation.Clarification
    let onCancel: () -> Void
    @AccessibilityFocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            Text("One clarification needed")
                .font(SuisuiTypography.compactLabel)
                .foregroundStyle(.secondary)
            Text(verbatim: clarification.prompt)
                .font(SuisuiTypography.cardTitle)
                .fixedSize(horizontal: false, vertical: true)
            Button("Cancel clarification", action: onCancel)
                .accessibilityHint("Cancels this question without changing Tasks or Projects.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .soloAssistantSignal()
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
    @FocusState private var isFocused: Bool

    /// Words already sent sit in the conversation above, not in the field.
    private var fieldText: String {
        if viewModel.clarificationQuestion != nil { return clarificationAnswer }
        return viewModel.unsentText
    }

    private var canSend: Bool {
        guard viewModel.clarificationQuestion != nil else { return viewModel.canSendUnsentText }
        return !clarificationAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var cancelBehavior: VoiceComposerCancelBehavior {
        VoiceComposerCancelBehavior(
            phase: viewModel.phase,
            hasClarification: viewModel.clarificationQuestion != nil,
            draftText: fieldText,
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

            field

            // Also the screen's structural marker: it is present in every state.
            Text("Nothing changes until you say OK.")
                .font(SuisuiTypography.compactLabel)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("voice-conversation-workspace")
            Text("To answer questions, related tasks are sent to the AI you connected.")
                .font(SuisuiTypography.compactLabel)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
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

    /// Writing on top, buttons below: the words get the whole width, and every
    /// button keeps its name even in the narrow panel.
    private var field: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            TextField(
                viewModel.clarificationQuestion == nil
                    ? localizedDisplay("Type a voice task request")
                    : localizedDisplay("Answer the clarification"),
                text: Binding(
                    get: { fieldText },
                    set: { value in
                        // Losing focus writes the same text back. That must not
                        // count as an edit, which would drop the proposal.
                        guard value != fieldText else { return }
                        if viewModel.clarificationQuestion == nil {
                            viewModel.write(value)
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
            .lineLimit(1...6)
            .textFieldStyle(.plain)
            .font(SuisuiTypography.body)
            .focused($isFocused)
            .onSubmit(send)
            .accessibilityLabel("Voice task request")
            .accessibilityIdentifier("voice-conversation-input")

            HStack(spacing: SuisuiSpacing.sm) {
                talkButton
                Spacer(minLength: 0)
                if cancelBehavior != .unavailable, viewModel.phase != .reviewReady || !fieldText.isEmpty {
                    cancelButton
                }
                sendButton
            }
        }
        .padding(.top, SuisuiSpacing.md)
        .padding([.horizontal, .bottom], SuisuiSpacing.sm)
        .background(
            SuisuiSurface.groupedContent,
            in: RoundedRectangle(cornerRadius: SuisuiRadius.card)
        )
        .overlay {
            RoundedRectangle(cornerRadius: SuisuiRadius.card).strokeBorder(
                isFocused ? SuisuiBrand.soloBlue : SuisuiBorder.subtle,
                lineWidth: isFocused ? 2 : 1
            )
        }
        .contentShape(RoundedRectangle(cornerRadius: SuisuiRadius.card))
        .onTapGesture { isFocused = true }
    }

    private var talkButton: some View {
        Button {
            Task {
                if isRecording {
                    await viewModel.stopRecording(outputURL: recordingOutputURL())
                } else {
                    await viewModel.startRecording()
                }
            }
        } label: {
            Label(isRecording ? "Stop" : "Talk", systemImage: isRecording ? "stop.fill" : "mic.fill")
        }
        .buttonStyle(.suisuiSecondary)
        .accessibilityLabel(isRecording ? "Stop recording" : "Record voice task")
    }

    private var cancelButton: some View {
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
        .buttonStyle(.suisuiSecondary)
        .disabled(isConfirmingDiscard)
        .accessibilityIdentifier("voice-conversation-cancel")
    }

    private var sendButton: some View {
        Button(action: send) {
            Label(
                viewModel.clarificationQuestion == nil
                    ? "Send for review"
                    : "Answer clarification",
                systemImage: "paperplane.fill"
            )
        }
        .buttonStyle(.suisuiPrimary)
        .disabled(!canSend)
        .accessibilityHint("Creates an approval-gated proposal. It does not run changes.")
        .accessibilityIdentifier(
            viewModel.clarificationQuestion == nil
                ? "voice-conversation-send-review"
                : "voice-conversation-submit-clarification"
        )
    }

    private func send() {
        guard canSend else { return }
        Task {
            if viewModel.clarificationQuestion != nil {
                let answer = clarificationAnswer
                clarificationAnswer = ""
                await viewModel.submitClarificationAnswer(answer)
            } else {
                await viewModel.sendUnsentText()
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
        viewModel.write("")
    }

    private func recordingOutputURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("suisui-conversation-\(UUID().uuidString).m4a")
    }
}

/// What became of the newest proposal once it was decided in Review.
private struct VoiceTaskConversationCloseout: View {
    let closeout: VoiceTaskConversationWorkspacePresentation.Closeout

    var body: some View {
        if closeout.createdCount + closeout.changedCount + closeout.unresolvedCount > 0 {
            HStack(spacing: SuisuiSpacing.lg) {
                value("Created", closeout.createdCount, icon: "plus.circle")
                value("Changed", closeout.changedCount, icon: "pencil.circle")
                value("Unresolved", closeout.unresolvedCount, icon: "questionmark.circle")
            }
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("voice-conversation-closeout")
        }
    }

    @ViewBuilder
    private func value(_ title: String, _ count: Int, icon: String) -> some View {
        if count > 0 {
            Label("\(localizedDisplay(title)): \(count)", systemImage: icon)
        }
    }
}
