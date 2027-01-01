import SuisuiCore
import SwiftUI

extension ProjectBoardTask {
    /// The one supporting line a task shows everywhere: when it is due, whether
    /// it repeats, and only an exceptional priority. Lateness is written out, so
    /// it never depends on seeing the red.
    var suisuiSupportingLine: String? {
        var components: [String] = []
        let dueLabel = status == .done
            ? localizedTaskDueLabel(self)
            : todayDueDisplayLabel(
                on: VisualEvidenceRuntimeContext.referenceDate(),
                calendar: VisualEvidenceRuntimeContext.runtimeCalendar(),
                locale: localizedDisplayLocale()
            )
        if let dueLabel {
            components.append(dueLabel)
        }
        if let recurrenceLabel = suisuiRecurrenceLabel {
            components.append(recurrenceLabel)
        }
        if priority == .high, status != .done {
            components.append(localizedDisplay("High priority"))
        }
        return components.isEmpty ? nil : components.joined(separator: " · ")
    }

    /// VoiceOver hears every value, including the ones the card leaves out.
    var suisuiAccessibilityMetadataValue: String {
        [
            localizedDisplay(status.title),
            localizedDisplay(priority.label),
            localizedTaskDueLabel(self) ?? localizedDisplay("No due date"),
            suisuiRecurrenceLabel
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }

    var suisuiRecurrenceLabel: String? {
        switch recurrence {
        case "daily": localizedDisplay("Daily")
        case "weekly": localizedDisplay("Weekly")
        case "monthly": localizedDisplay("Monthly")
        default: nil
        }
    }

    /// Red means one thing: this is late.
    var suisuiSupportingColor: Color {
        status != .done && isOverdueForToday(on: VisualEvidenceRuntimeContext.referenceDate())
            ? SuisuiTone.danger.color
            : SuisuiTone.neutral.color
    }
}

/// The round check that finishes a task. Same symbol and size on every screen.
struct TaskCompletionButton: View {
    let isDone: Bool
    let taskTitle: String
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(isDone ? SuisuiTone.positive.color : SuisuiTone.neutral.color)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(localizedDisplay(isDone ? "Mark incomplete" : "Mark complete"))
        .accessibilityLabel(localizedDisplay(isDone ? "Mark incomplete" : "Mark complete"))
        .accessibilityValue(taskTitle)
        .accessibilityIdentifier(identifier)
    }
}

/// A full-width task row: check, title, one supporting line. Pressing anywhere
/// but the check opens the details.
struct ProjectBoardTaskRow: View {
    let task: ProjectBoardTask
    /// Extra context a screen needs, such as why the row is listed here.
    var note: String?
    var isSelected = false
    /// Workflow desks and project pages keep separate automation names.
    var completionIdentifierPrefix = "project-task-completion"
    let openIdentifier: String
    let onToggleCompletion: () -> Void
    let onOpen: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: SuisuiSpacing.sm) {
            TaskCompletionButton(
                isDone: task.status == .done,
                taskTitle: task.title,
                identifier: "\(completionIdentifierPrefix)-\(task.id)",
                action: onToggleCompletion
            )
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: task.title)
                        .font(SuisuiTypography.body.weight(.medium))
                        .strikethrough(task.status == .done)
                        .lineLimit(2)
                        .truncationMode(.tail)
                    if let supportingLine {
                        Text(verbatim: supportingLine)
                            .font(SuisuiTypography.metadata)
                            .foregroundStyle(task.suisuiSupportingColor)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(task.title)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Open task \(task.title)")
            .accessibilityValue(task.suisuiAccessibilityMetadataValue)
            .accessibilityHint("Opens task details in the inspector.")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityIdentifier(openIdentifier)
        }
        .padding(SuisuiSpacing.sm)
        .background(
            isSelected ? SuisuiSurface.elevatedSelection : AnyShapeStyle(Color.clear),
            in: RoundedRectangle(cornerRadius: SuisuiRadius.control, style: .continuous)
        )
    }

    private var supportingLine: String? {
        let parts = [note, task.suisuiSupportingLine].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// An optional calendar day. Nobody should have to type a date format.
struct OptionalDayPicker: View {
    let title: LocalizedStringKey
    /// `yyyy-MM-dd`, or empty for no date.
    @Binding var day: String
    let identifier: String
    let hint: LocalizedStringKey

    var body: some View {
        HStack(spacing: SuisuiSpacing.sm) {
            Toggle(title, isOn: hasDay)
                .toggleStyle(.checkbox)
                .accessibilityIdentifier(identifier)
                .accessibilityHint(hint)
            if !day.isEmpty {
                DatePicker(title, selection: date, displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityIdentifier("\(identifier)-date")
            }
        }
    }

    private var calendar: Calendar { VisualEvidenceRuntimeContext.runtimeCalendar() }

    private var hasDay: Binding<Bool> {
        Binding(
            get: { !day.isEmpty },
            set: { isOn in
                day = isOn
                    ? SuisuiTimestampDisplay.dayKey(VisualEvidenceRuntimeContext.referenceDate(), calendar: calendar)
                    : ""
            }
        )
    }

    private var date: Binding<Date> {
        Binding(
            get: { SuisuiTimestampDisplay.parse(day)?.date ?? VisualEvidenceRuntimeContext.referenceDate() },
            set: { day = SuisuiTimestampDisplay.dayKey($0, calendar: calendar) }
        )
    }
}
