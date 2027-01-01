import SuisuiCore
import SwiftUI

/// Today's single way to add work. Everything typed here lands in the Inbox;
/// nothing on this bar changes the tasks already planned for today.
struct TodayCaptureBar: View {
    @Binding var commandTitle: String
    @FocusState.Binding var isFocused: Bool
    @ObservedObject var viewModel: TodayFeatureViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            HStack(spacing: SuisuiSpacing.sm) {
                Image(systemName: "tray.and.arrow.down")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Add something to your Inbox", text: $commandTitle)
                    .textFieldStyle(.plain)
                    .focused($isFocused)
                    .onSubmit(addInboxItem)
                    .accessibilityIdentifier("today-command-capture-field")
                    .accessibilityLabel("Today command title")
                    .accessibilityHint("Adds a local Inbox item without changing today's existing task statuses.")
                Button(action: addInboxItem) {
                    Label("Add to Inbox", systemImage: "plus")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .disabled(!canAddCommand)
                .help("Add this command to Inbox")
                .accessibilityIdentifier("today-command-add")
                .accessibilityLabel("Add to Inbox")
                .accessibilityHint("Creates a local Inbox item while keeping the recommended focus action primary.")
                starterMenu
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .background(SuisuiSurface.groupedContent, in: RoundedRectangle(cornerRadius: SuisuiRadius.card))
            .overlay {
                RoundedRectangle(cornerRadius: SuisuiRadius.card)
                    .stroke(isFocused ? SuisuiBrand.soloBlue : SuisuiBorder.subtle, lineWidth: 1)
            }

            if let feedback = viewModel.commandFeedback {
                Label(feedback, systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("today-command-feedback")
            }
        }
    }

    private var starterMenu: some View {
        Menu {
            Button {
                prefill(localizedDisplay("Plan tomorrow: "))
            } label: {
                Label("Plan Tomorrow", systemImage: "calendar.badge.plus")
            }
            .accessibilityIdentifier("today-common-chip-plan-tomorrow")
            .accessibilityHint("Prefills the Today command field without writing Calendar.")

            Button {
                prefill(localizedDisplay("Prepare meeting: "))
            } label: {
                Label("Prepare Meeting", systemImage: "person.2")
            }
            .accessibilityIdentifier("today-common-chip-prepare-meeting")
            .accessibilityHint("Prefills the Today command field for a meeting preparation task.")

            Button {
                prefill(localizedDisplay("Draft reply: "))
            } label: {
                Label("Draft Reply", systemImage: "arrowshape.turn.up.left")
            }
            .accessibilityIdentifier("today-common-chip-draft-reply")
            .accessibilityHint("Prefills the Today command field for a reply draft task.")
        } label: {
            Label("Start From", systemImage: "text.badge.plus")
                .labelStyle(.iconOnly)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Start from a common phrase")
        .accessibilityIdentifier("today-secondary-actions-menu")
        .accessibilityLabel("Start from a common phrase")
    }

    private func prefill(_ text: String) {
        commandTitle = text
        isFocused = true
    }

    private func addInboxItem() {
        guard canAddCommand else {
            return
        }
        _ = viewModel.submitCommand(trimmedCommandTitle)
        commandTitle = ""
    }

    private var trimmedCommandTitle: String {
        commandTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canAddCommand: Bool {
        // Starters intentionally prefill incomplete drafts. A trailing prefix
        // marker keeps them out of the Inbox until the user adds the content.
        !trimmedCommandTitle.isEmpty && !trimmedCommandTitle.hasSuffix(":")
    }
}
