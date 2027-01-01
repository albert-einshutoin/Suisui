import Foundation

/// Everything in Today that is waiting for an answer, as one short stack.
///
/// Approvals, missed work, and unsorted Inbox items used to be three places to
/// remember to visit. They are the same act — "what should happen to this?" —
/// so Today asks them one at a time, in the order an unanswered question costs
/// the most: outside effects first, then promises already broken, then notes.
public struct TodayDecisionDeck: Equatable, Sendable {
    public enum Card: Identifiable, Equatable, Sendable {
        case approval(AssistantQueueReadModelRow)
        case missed(MissedTaskReviewItem)
        case inbox(ProjectBoardTask)

        public var id: String {
            switch self {
            case .approval(let row): "approval-\(row.id)"
            case .missed(let item): "missed-\(item.id)"
            case .inbox(let task): "inbox-\(task.id)"
            }
        }

        /// The board task a card is about, when it is about one.
        public var taskID: Int64? {
            switch self {
            case .approval: nil
            case .missed(let item): item.id
            case .inbox(let task): task.id
            }
        }

        public var isMissedWork: Bool {
            if case .missed = self { return true }
            return false
        }
    }

    public let cards: [Card]

    public var count: Int { cards.count }
    public var isEmpty: Bool { cards.isEmpty }
    public var containsMissedWork: Bool { cards.contains(where: \.isMissedWork) }

    /// Tasks the deck is asking about, so the list below does not repeat them.
    public var taskIDs: Set<Int64> { Set(cards.compactMap(\.taskID)) }

    /// - Parameters:
    ///   - nextUpTaskID: The task already presented as the one thing to do now.
    ///     Asking about it again underneath would be the same question twice.
    ///   - skipped: Card identifiers the person put off, oldest first. Skipped
    ///     cards go to the back of the stack; they never leave it, so the
    ///     remaining count stays honest.
    ///   - leadsWithMissedWork: Someone asked for their missed work by name, so
    ///     it comes before the approvals until they skip past it.
    public init(
        approvals: [AssistantQueueReadModelRow],
        missed: [MissedTaskReviewItem],
        inbox: [ProjectBoardTask],
        nextUpTaskID: Int64? = nil,
        skipped: [String] = [],
        leadsWithMissedWork: Bool = false
    ) {
        // Work that merely has no date was not missed. It belongs to the
        // calendar's unscheduled list; asking about it here would immediately
        // re-ask every Inbox item just answered with "keep as a task".
        let missed = missed.filter { item in
            item.id != nextUpTaskID
                && item.reasons.contains { $0 == .overdue || $0 == .blocked || $0 == .stale }
        }
        let missedIDs = Set(missed.map(\.id))
        let inbox = inbox.filter { $0.id != nextUpTaskID && !missedIDs.contains($0.id) }

        let ordered = leadsWithMissedWork
            ? missed.map(Card.missed) + approvals.map(Card.approval) + inbox.map(Card.inbox)
            : approvals.map(Card.approval) + missed.map(Card.missed) + inbox.map(Card.inbox)
        let skippedRank = Dictionary(
            skipped.enumerated().map { ($0.element, $0.offset) },
            uniquingKeysWith: { _, latest in latest }
        )
        cards = ordered.filter { skippedRank[$0.id] == nil }
            + ordered
            .filter { skippedRank[$0.id] != nil }
            .sorted { (skippedRank[$0.id] ?? 0) < (skippedRank[$1.id] ?? 0) }
    }
}
