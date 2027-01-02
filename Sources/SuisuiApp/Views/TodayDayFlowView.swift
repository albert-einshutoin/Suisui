import SuisuiCore
import SwiftUI

/// The day as a line: what is fixed to a time, where the day stands now, and
/// how much room is left.
struct TodayDayFlowView: View {
    let blocks: [WeeklyScheduleBlock]
    let events: [ExternalScheduleEvent]
    let workload: TodayWorkloadSnapshot
    let toggleCompletion: (Int64) -> Void
    let openTask: (Int64) -> Void
    let openSchedule: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.md) {
            HStack(alignment: .firstTextBaseline) {
                Text("Today's Flow")
                    .font(SuisuiTypography.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: SuisuiSpacing.sm)
                Button("Open Schedule", action: openSchedule)
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("today-open-schedule")
            }
            TodayWorkloadLine(workload: workload)
            // The line for the current moment moves without anyone touching it.
            TimelineView(.everyMinute) { _ in
                let now = VisualEvidenceRuntimeContext.referenceDate()
                let flow = TodayDayFlow(
                    blocks: blocks,
                    events: events,
                    now: now,
                    calendar: VisualEvidenceRuntimeContext.runtimeCalendar()
                )
                if flow.hasCommitments {
                    timeline(flow, now: now)
                } else {
                    Text("Nothing has a set time today.")
                        .font(SuisuiTypography.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .soloCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-day-flow")
    }

    private func timeline(_ flow: TodayDayFlow, now: Date) -> some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.sm) {
            ForEach(flow.allDayEvents) { event in
                row(time: localizedDisplay("All day")) {
                    eventTitle(event)
                }
                .accessibilityElement(children: .combine)
            }
            ForEach(flow.rows) { item in
                rowView(item)
                    .opacity(TodayDayFlow.isPast(item, at: now) ? 0.55 : 1)
            }
        }
    }

    @ViewBuilder
    private func rowView(_ item: TodayDayFlow.Row) -> some View {
        switch item {
        case .task(let block):
            row(time: time(block.startAt)) {
                HStack(alignment: .top, spacing: SuisuiSpacing.xs) {
                    Button { openTask(block.task.id) } label: {
                        commitment(title: block.task.title, detail: length(from: block.startAt, to: block.endAt))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(block.task.title)
                    .accessibilityLabel("Open task \(block.task.title)")
                    .accessibilityValue(time(block.startAt))
                    .accessibilityIdentifier("today-flow-task-\(block.task.id)")
                    TaskCompletionButton(
                        isDone: block.task.status == .done,
                        taskTitle: block.task.title,
                        identifier: "workflow-task-completion-\(block.task.id)",
                        action: { toggleCompletion(block.task.id) }
                    )
                }
            }
        case .event(let event):
            row(time: time(event.startAt)) { eventTitle(event) }
                .accessibilityElement(children: .combine)
        case .free(let from, let to):
            row(time: "") {
                Text(verbatim: localizedDisplay("%@ free", length(from: from, to: to) ?? ""))
                    .font(SuisuiTypography.metadata)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        case .now(let now):
            HStack(spacing: SuisuiSpacing.sm) {
                Text(verbatim: time(now))
                    .font(SuisuiTypography.metadata.weight(.semibold).monospacedDigit())
                    .frame(width: Self.timeWidth, alignment: .leading)
                Rectangle()
                    .frame(height: 2)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(SuisuiBrand.soloBlue)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(localizedDisplay("Now, %@", time(now)))
            .accessibilityIdentifier("today-flow-now")
        }
    }

    private static let timeWidth: CGFloat = 52

    private func row(time: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: SuisuiSpacing.sm) {
            Text(verbatim: time)
                .font(SuisuiTypography.metadata.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: Self.timeWidth, alignment: .leading)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func eventTitle(_ event: ExternalScheduleEvent) -> some View {
        commitment(
            title: event.title,
            detail: event.isAllDay ? event.location : length(from: event.startAt, to: event.endAt)
        )
        // Calendar entries are somebody else's record. The bar marks them as
        // something to read, not something to check off.
        .padding(.leading, SuisuiSpacing.sm)
        .overlay(alignment: .leading) {
            Capsule()
                .fill(SuisuiTone.neutral.color)
                .frame(width: 3)
                .accessibilityHidden(true)
        }
    }

    private func commitment(title: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title)
                .font(SuisuiTypography.body.weight(.medium))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if let detail, !detail.isEmpty {
                Text(verbatim: detail)
                    .font(SuisuiTypography.metadata)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func time(_ date: Date?) -> String {
        guard let date else { return "" }
        return SuisuiTimestampDisplay.time(
            date,
            calendar: VisualEvidenceRuntimeContext.runtimeCalendar(),
            locale: localizedDisplayLocale()
        )
    }

    private func length(from start: Date?, to end: Date?) -> String? {
        guard let start, let end, end > start else { return nil }
        return localizedDurationMinutes(Int(end.timeIntervalSince(start) / 60))
    }
}

/// How full the day is, in one line.
private struct TodayWorkloadLine: View {
    let workload: TodayWorkloadSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: SuisuiSpacing.xs) {
            ProgressView(value: min(workload.ratio, 1))
                .tint(workload.isOverCapacity ? SuisuiTone.caution.color : SuisuiBrand.soloBlue)
                .accessibilityHidden(true)
            Text(verbatim: workload.isOverCapacity ? overLabel : plannedLabel)
                .font(SuisuiTypography.metadata)
                .foregroundStyle(workload.isOverCapacity ? SuisuiTone.caution.color : SuisuiTone.neutral.color)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("today-workload-card")
        .accessibilityLabel(plannedLabel)
        .accessibilityValue(workload.isOverCapacity ? overLabel : "")
    }

    private var plannedLabel: String {
        localizedDisplay(
            "%@ of %@ planned",
            localizedDurationMinutes(workload.plannedMinutes),
            localizedDurationMinutes(workload.capacityMinutes)
        )
    }

    private var overLabel: String {
        localizedDisplay(
            "%@ more than a day holds",
            localizedDurationMinutes(workload.plannedMinutes - workload.capacityMinutes)
        )
    }
}
