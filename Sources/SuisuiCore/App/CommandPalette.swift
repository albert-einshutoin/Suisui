import Foundation

/// Actions the Project Board command palette (⌘K) can execute.
public enum CommandPaletteActionKind: Equatable, Sendable {
    /// Presentation supplies the exact previewed local draft on execution.
    case createInboxTask(draft: InboxTaskDraft)
    case openDestination(ProjectBoardSidebarDestination)
    case openProject(id: Int64, title: String)
    case openSmartList(id: String, name: String)
    case openVoiceCommandWindow
    case openSettingsWindow
    /// Content-search hit on a task title/detail. Reveals the task on the
    /// board: the owning project when one exists, otherwise the Inbox.
    case revealTask(id: Int64, projectID: Int64?, title: String)
    /// Open a read-only preview of the exact local content shown by search.
    case openKnowledgeFrame(id: Int64, name: String, content: String)
}

/// A full-text/content hit produced by a palette content-search provider.
/// `content` carries the raw matched text (task detail or knowledge body);
/// `CommandPaletteComposer.contentItems` turns it into a one-line snippet.
public struct CommandPaletteContentMatch: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        case task(id: Int64, projectID: Int64?)
        case knowledge(id: Int64)
    }

    public let source: Source
    public let title: String
    public let content: String

    public init(source: Source, title: String, content: String) {
        self.source = source
        self.title = title
        self.content = content
    }
}

/// Injected palette content-search closure. The UI debounces keystrokes and
/// calls this off the main actor; tests substitute their own closure while
/// the app wires the SQLite-backed `CommandPaletteContentSearchService`.
public typealias CommandPaletteContentSearch = @Sendable (String) throws -> [CommandPaletteContentMatch]

public struct CommandPaletteItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let systemImage: String
    public let kind: CommandPaletteActionKind

    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        systemImage: String,
        kind: CommandPaletteActionKind
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.kind = kind
    }
}

/// Pure composition logic for the command palette so ordering, filtering, and
/// capping stay deterministic and unit-testable without SwiftUI.
public enum CommandPaletteComposer {
    public static let maxItemCount = 12
    public static let maxEmptyQueryProjectCount = 5
    /// Content matches only appear for queries of at least this many characters.
    public static let minimumContentSearchQueryLength = 2
    /// The "Content matches" section shows at most this many hits in total.
    public static let maxContentItemCount = 5
    /// Snippets are clamped to roughly this many characters on a single line.
    public static let contentSnippetCharacterLimit = 60

    /// Places the palette offers: the three always-visible ones first, then the
    /// lists kept in the More menu.
    public static let defaultDestinations: [ProjectBoardSidebarDestination] = [
        .today,
        .schedule,
        .projects,
        .inbox,
        .assistantQueue,
        .done,
        .catchUp
    ]

    /// `localize` returns the name shown for a built-in item, so a query typed
    /// in the app's language finds it as well as its English name.
    public static func items(
        query: String,
        projects: [(id: Int64, title: String, isArchived: Bool)],
        destinations: [ProjectBoardSidebarDestination] = defaultDestinations,
        smartLists: [(id: String, name: String)] = [],
        localize: @escaping (String) -> String = { $0 }
    ) -> [CommandPaletteItem] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeProjects = projects.filter { !$0.isArchived }

        guard !trimmedQuery.isEmpty else {
            var items = [secretaryItem]
            items.append(contentsOf: destinations.map(destinationItem))
            items.append(settingsWindowItem)
            items.append(contentsOf: smartLists.map(smartListItem))
            items.append(contentsOf: activeProjects.prefix(maxEmptyQueryProjectCount).map(projectItem))
            return Array(items.prefix(maxItemCount))
        }

        var candidates = [secretaryItem]
        candidates.append(contentsOf: destinations.map(destinationItem))
        candidates.append(settingsWindowItem)
        candidates.append(contentsOf: smartLists.map(smartListItem))
        candidates.append(contentsOf: activeProjects.map(projectItem))

        let matches = candidates
            .compactMap { item -> (item: CommandPaletteItem, score: Int)? in
                let score = names(of: item, localize: localize)
                    .compactMap { fuzzyScore(query: trimmedQuery, candidate: $0) }
                    .max()
                return score.map { (item, $0) }
            }
            .sorted { lhs, rhs in
                if lhs.score != rhs.score {
                    return lhs.score > rhs.score
                }
                if lhs.item.title != rhs.item.title {
                    return lhs.item.title < rhs.item.title
                }
                return lhs.item.id < rhs.item.id
            }

        // Return runs the first row. Typing the full name of a place means going
        // there; everything else is captured first.
        let isFullName: (CommandPaletteItem) -> Bool = { item in
            names(of: item, localize: localize).contains {
                $0.compare(trimmedQuery, options: [.caseInsensitive, .widthInsensitive]) == .orderedSame
            }
        }
        var items = matches.map(\.item).filter(isFullName)
        items.append(createInboxTaskItem(title: trimmedQuery))
        items.append(contentsOf: matches.map(\.item).filter { !isFullName($0) })
        return Array(items.prefix(maxItemCount))
    }

    /// Items for the "Content matches" section rendered after the fuzzy
    /// results. Empty until the query reaches
    /// `minimumContentSearchQueryLength`; capped at `maxContentItemCount`.
    /// Provider order is preserved so the SQLite service controls ranking.
    public static func contentItems(
        query: String,
        matches: [CommandPaletteContentMatch]
    ) -> [CommandPaletteItem] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedQuery.count >= minimumContentSearchQueryLength else {
            return []
        }

        return matches.prefix(maxContentItemCount).map { match in
            let snippet = contentSnippet(from: match.content, query: trimmedQuery)
            switch match.source {
            case let .task(id, projectID):
                return CommandPaletteItem(
                    id: "fts-task-\(id)",
                    title: match.title,
                    subtitle: snippet.isEmpty ? nil : snippet,
                    systemImage: "text.magnifyingglass",
                    kind: .revealTask(id: id, projectID: projectID, title: match.title)
                )
            case let .knowledge(id):
                return CommandPaletteItem(
                    id: "fts-knowledge-\(id)",
                    title: match.title,
                    subtitle: snippet.isEmpty ? nil : snippet,
                    systemImage: "book",
                    kind: .openKnowledgeFrame(id: id, name: match.title, content: match.content)
                )
            }
        }
    }

    /// Full visible row order for the palette: fuzzy results first, then the
    /// content-match section. Kept in the composer so ordering is unit-tested
    /// without SwiftUI.
    public static func visibleItems(
        primary: [CommandPaletteItem],
        content: [CommandPaletteItem]
    ) -> [CommandPaletteItem] {
        primary + content
    }

    /// One-line matched fragment: newlines flattened, clamped to about
    /// `contentSnippetCharacterLimit` characters around the first
    /// case-insensitive occurrence of `query` (falling back to the prefix).
    public static func contentSnippet(from content: String, query: String) -> String {
        let flattened = content
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard flattened.count > contentSnippetCharacterLimit else {
            return flattened
        }

        let characters = Array(flattened)
        var matchStart = 0
        if let range = flattened.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
            matchStart = flattened.distance(from: flattened.startIndex, to: range.lowerBound)
        }
        // Keep a little leading context so the matched fragment reads naturally.
        let leadingContext = 15
        let start = max(0, min(matchStart - leadingContext, characters.count - contentSnippetCharacterLimit))
        let end = min(characters.count, start + contentSnippetCharacterLimit)
        var snippet = String(characters[start..<end]).trimmingCharacters(in: .whitespaces)
        if start > 0 {
            snippet = "…" + snippet
        }
        if end < characters.count {
            snippet += "…"
        }
        return snippet
    }

    /// Case-insensitive subsequence match. Returns nil when `query` is not a
    /// subsequence of `candidate`; otherwise a deterministic score that rewards
    /// contiguous prefixes, word boundaries, and contiguous runs.
    public static func fuzzyScore(query: String, candidate: String) -> Int? {
        let queryCharacters = Array(query.lowercased())
        let candidateCharacters = Array(candidate.lowercased())
        guard !queryCharacters.isEmpty else {
            return 0
        }
        guard queryCharacters.count <= candidateCharacters.count else {
            return nil
        }

        var score = 0
        var queryIndex = 0
        var previousMatchIndex = -2
        for candidateIndex in candidateCharacters.indices {
            guard queryIndex < queryCharacters.count else {
                break
            }
            guard candidateCharacters[candidateIndex] == queryCharacters[queryIndex] else {
                continue
            }
            score += 1
            if candidateIndex == previousMatchIndex + 1 {
                score += 2
            }
            if candidateIndex == 0 {
                score += 4
            } else {
                let previousCharacter = candidateCharacters[candidateIndex - 1]
                if !previousCharacter.isLetter && !previousCharacter.isNumber {
                    score += 3
                }
            }
            previousMatchIndex = candidateIndex
            queryIndex += 1
        }
        guard queryIndex == queryCharacters.count else {
            return nil
        }
        if candidateCharacters.starts(with: queryCharacters) {
            score += 5
        }
        return score
    }

    /// Project and saved-list names are the user's own words and are never
    /// translated.
    private static func names(of item: CommandPaletteItem, localize: @escaping (String) -> String) -> [String] {
        switch item.kind {
        case .openDestination, .openVoiceCommandWindow, .openSettingsWindow:
            [item.title, localize(item.title)]
        default:
            [item.title]
        }
    }

    private static func destinationItem(_ destination: ProjectBoardSidebarDestination) -> CommandPaletteItem {
        CommandPaletteItem(
            id: "destination-\(destination.accessibilityIdentifierSuffix)",
            title: destination.title,
            systemImage: destination.systemImage,
            kind: .openDestination(destination)
        )
    }

    private static func projectItem(_ project: (id: Int64, title: String, isArchived: Bool)) -> CommandPaletteItem {
        CommandPaletteItem(
            id: "project-\(project.id)",
            title: project.title,
            systemImage: "folder",
            kind: .openProject(id: project.id, title: project.title)
        )
    }

    private static func smartListItem(_ smartList: (id: String, name: String)) -> CommandPaletteItem {
        CommandPaletteItem(
            id: "smart-list-\(smartList.id)",
            title: smartList.name,
            subtitle: "Smart List",
            systemImage: "line.3.horizontal.decrease.circle",
            kind: .openSmartList(id: smartList.id, name: smartList.name)
        )
    }

    private static var secretaryItem: CommandPaletteItem {
        CommandPaletteItem(
            id: "window-voice-command",
            title: "Secretary",
            systemImage: "person.crop.circle",
            kind: .openVoiceCommandWindow
        )
    }

    private static var settingsWindowItem: CommandPaletteItem {
        CommandPaletteItem(
            id: "window-settings",
            title: "Settings",
            systemImage: "gearshape",
            kind: .openSettingsWindow
        )
    }

    private static func createInboxTaskItem(title: String) -> CommandPaletteItem {
        CommandPaletteItem(
            id: "create-inbox-task",
            title: title,
            subtitle: "Add to Inbox",
            systemImage: "plus.circle",
            kind: .createInboxTask(draft: InboxTaskDraft(title: title))
        )
    }
}
