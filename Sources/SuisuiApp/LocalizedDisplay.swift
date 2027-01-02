import Foundation
import SuisuiCore
import SwiftUI

/// Locale used by imperative formatters that do not inherit SwiftUI's
/// environment. Without this bridge, selecting Japanese in Suisui translated
/// labels while dates continued to follow the macOS language.
func localizedDisplayLocale() -> Locale {
    guard let preference = AppLanguagePreference.environmentOverride
        ?? AppLanguagePreference(
            rawValue: UserDefaults.standard.string(forKey: AppLanguagePreference.storageKey) ?? ""
        ),
        preference != .system else {
        return .autoupdatingCurrent
    }
    return preference.locale
}

func localizedDisplay(_ key: String) -> String {
    if let preference = AppLanguagePreference.environmentOverride
        ?? AppLanguagePreference(rawValue: UserDefaults.standard.string(forKey: AppLanguagePreference.storageKey) ?? ""),
       preference != .system,
       let localizationBundle = localizedDisplayBundle(for: preference) {
        // Dynamic status strings do not inherit SwiftUI's environment locale.
        // Resolve them from the same explicit app preference so visible text,
        // help, and accessibility values cannot drift to the system language.
        return localizationBundle.localizedString(forKey: key, value: key, table: nil)
    }
    return String(localized: String.LocalizationValue(key))
}

func localizedDisplayBundle(
    for preference: AppLanguagePreference,
    appBundle: Bundle = .main
) -> Bundle? {
    if let packagedAppBundle = localizationBundle(for: preference, in: appBundle) {
        return packagedAppBundle
    }

    // SwiftPM tests run with an XCTest host whose main bundle has no app
    // localizations. Keep Bundle.module in this fallback branch: its generated
    // accessor can fatal if evaluated in a packaged app without that sidecar.
    return localizationBundle(for: preference, in: Bundle.module)
}

private func localizationBundle(for preference: AppLanguagePreference, in bundle: Bundle) -> Bundle? {
    guard let localizationPath = bundle.path(forResource: preference.localeIdentifier, ofType: "lproj") else {
        return nil
    }
    return Bundle(path: localizationPath)
}

func localizedDisplay(_ formatKey: String, _ arguments: CVarArg...) -> String {
    String(format: localizedDisplay(formatKey), arguments: arguments)
}

/// Picks the singular or plural catalog key for a counted noun.
///
/// English needs a different noun form for exactly one item; Japanese does not.
/// Both catalogs therefore carry both keys and the count selects between them
/// here, instead of every surface calling `String(format: "%d tasks", 1)` and
/// shipping "1 tasks". When Suisui adds a locale with more than two plural
/// categories this should move to a `Localizable.stringsdict`; until then the
/// explicit two-key form is what the app's language-override bundle lookup can
/// resolve without a format-expansion step.
func localizedCount(_ count: Int, one singularKey: String, other pluralKey: String) -> String {
    localizedDisplay(count == 1 ? singularKey : pluralKey, count)
}

/// A capacity picker must expose every 30-minute step distinctly to both the
/// visual label and VoiceOver; rounding to whole hours made adjacent values
/// such as 60 and 90 minutes indistinguishable.
func localizedDurationMinutes(_ minutes: Int) -> String {
    let bounded = max(0, minutes)
    let hours = bounded / 60
    let remainingMinutes = bounded % 60
    switch (hours, remainingMinutes) {
    case (0, _):
        return localizedDisplay("%d m", remainingMinutes)
    case (_, 0):
        return localizedDisplay("%d h", hours)
    default:
        return localizedDisplay("%d h %d m", hours, remainingMinutes)
    }
}

func localizedTaskCount(_ count: Int) -> String {
    localizedCount(count, one: "%d task", other: "%d tasks")
}

func localizedInboxCaptureSource(_ source: InboxCaptureSourceKind) -> String {
    switch source {
    case .voiceMemo:
        localizedDisplay("Voice memo")
    }
}

func localizedInboxCaptureClassification(_ status: InboxCaptureClassificationStatus) -> String {
    switch status {
    case .unclassified:
        localizedDisplay("Unclassified")
    case .classified:
        localizedDisplay("Classified")
    case .dismissed:
        localizedDisplay("Dismissed")
    }
}

func localizedInboxCaptureTranscription(_ status: InboxCaptureTranscriptionStatus) -> String {
    switch status {
    case .pending:
        localizedDisplay("Pending")
    case .succeeded:
        localizedDisplay("Succeeded")
    case .failed:
        localizedDisplay("Failed")
    }
}

func localizedInboxCaptureDuration(_ durationSeconds: Double) -> String {
    // A media-player clock is scannable in both locales and matches the
    // reference Inbox waveform; keep raw seconds out of the review surface.
    let totalSeconds = max(Int(durationSeconds.rounded()), 0)
    return String(format: "%02d:%02d", totalSeconds / 60, totalSeconds % 60)
}

/// The human field name shown on the approval surface. `SuisuiCore` hands over
/// a localization key for known planning arguments and the raw argument key for
/// anything outside that vocabulary; both resolve through the same catalog, so
/// an unmapped key stays visible rather than being silently relabelled.
func localizedReviewFieldLabel(_ field: ReviewActionField) -> String {
    localizedDisplay(field.labelKey)
}

/// The value a person is actually approving. Stored timestamps become readable
/// local dates and machine booleans become words; everything else is passed
/// through untouched so the reviewed text is exactly the text that will run.
func localizedReviewFieldValue(_ field: ReviewActionField) -> String {
    switch field.kind {
    case .timestamp:
        return SuisuiTimestampDisplay.absolute(
            field.rawValue,
            calendar: VisualEvidenceRuntimeContext.runtimeCalendar(),
            locale: localizedDisplayLocale()
        )
    case .flag:
        return localizedDisplay(field.rawValue == "true" ? "Yes" : "No")
    case .text, .identifier, .other:
        return localizedReviewEnumValue(field)
    }
}

func localizedTaskDueLabel(_ task: ProjectBoardTask) -> String? {
    task.dueAt.map {
        SuisuiTimestampDisplay.dayLabel(
            $0,
            locale: localizedDisplayLocale()
        )
    }
}

/// Planning arguments carry enum values in their wire casing (`high`,
/// `in_progress`). The catalog already holds the display forms used everywhere
/// else in the app, so reuse them instead of showing the wire value.
private func localizedReviewEnumValue(_ field: ReviewActionField) -> String {
    guard ["priority", "status"].contains(field.key.lowercased()) else {
        return field.rawValue
    }
    let normalized = field.rawValue
        .replacingOccurrences(of: "_", with: " ")
        .split(separator: " ")
        .map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }
        .joined(separator: " ")
    return localizedDisplay(normalized)
}

func localizedRiskLevel(_ riskLevel: RiskLevel) -> String {
    switch riskLevel {
    case .read:
        localizedDisplay("Read only")
    case .draft:
        localizedDisplay("Draft")
    case .write:
        localizedDisplay("Write")
    case .danger:
        localizedDisplay("Dangerous")
    }
}

/// Read models carry the risk as text because receipts are stored redacted.
func localizedRiskLabel(_ label: String) -> String {
    RiskLevel(rawValue: label.lowercased()).map(localizedRiskLevel) ?? localizedDisplay(label)
}

/// Names a permission in words for review. A label this app does not know is
/// shown as it is, so a reviewer never loses sight of a requested permission.
func localizedCapabilityLabel(_ label: String) -> String {
    if let tool = ActionTool(rawValue: label) {
        return localizedActionTool(tool)
    }
    switch label {
    case "permission.calendar": return localizedDisplay("Calendar access")
    case "permission.reminders": return localizedDisplay("Reminders access")
    case "permission.notifications": return localizedDisplay("Notifications access")
    case "permission.fileAccess": return localizedDisplay("File access")
    case "permission.microphone": return localizedDisplay("Microphone access")
    case "connected_mac_required": return localizedDisplay("Connected Mac required")
    case "provider_execution_approval": return localizedDisplay("Execution approval")
    default: break
    }
    let parts = label.split(separator: ".", maxSplits: 2).map(String.init)
    guard parts.count == 3 else { return label }
    switch parts[0] {
    case "mcp": return localizedDisplay("External tool: %@ / %@", parts[1], parts[2])
    case "connector": return localizedDisplay("External service: %@ / %@", parts[1], parts[2])
    default: return label
    }
}

func localizedActionTool(_ tool: ActionTool) -> String {
    switch tool {
    case .projectCreate: localizedDisplay("Create project")
    case .projectUpdate: localizedDisplay("Update project")
    case .projectList: localizedDisplay("List projects")
    case .projectGet: localizedDisplay("View project")
    case .projectComplete: localizedDisplay("Complete project")
    case .projectDelete: localizedDisplay("Delete project")
    case .taskCreate: localizedDisplay("Create task")
    case .taskBulkCreate: localizedDisplay("Create multiple tasks")
    case .taskList: localizedDisplay("List tasks")
    case .taskGet: localizedDisplay("View task")
    case .taskUpdate: localizedDisplay("Update task")
    case .taskComplete: localizedDisplay("Complete task")
    case .taskDelete: localizedDisplay("Delete task")
    case .taskListDue: localizedDisplay("List due tasks")
    case .taskListOverdue: localizedDisplay("List overdue tasks")
    case .notificationSchedule: localizedDisplay("Schedule notification")
    case .notificationScheduleRelative: localizedDisplay("Schedule relative notification")
    case .notificationScheduleOverdueRule: localizedDisplay("Schedule overdue reminder")
    case .notificationCancel: localizedDisplay("Cancel notification")
    case .notificationList: localizedDisplay("List notifications")
    case .calendarCreateEvent: localizedDisplay("Create calendar event")
    case .calendarCreateDeadline: localizedDisplay("Create deadline event")
    case .calendarCreateWorkBlock: localizedDisplay("Create work block")
    case .remindersCreate: localizedDisplay("Create reminder")
    case .remindersBulkCreate: localizedDisplay("Create multiple reminders")
    case .remindersMarkComplete: localizedDisplay("Complete reminder")
    case .filesystemCreateDirectory: localizedDisplay("Create folder")
    case .filesystemCreateMarkdownFile: localizedDisplay("Create Markdown file")
    case .filesystemCreateArtifactsFromFrame: localizedDisplay("Create files from frame")
    case .filesystemScanProjectArtifacts: localizedDisplay("Scan project files")
    case .frameSearch: localizedDisplay("Search frames")
    case .frameList: localizedDisplay("List frames")
    case .frameGet: localizedDisplay("View frame")
    case .frameCreate: localizedDisplay("Create frame")
    case .frameUpdate: localizedDisplay("Update frame")
    case .frameDelete: localizedDisplay("Delete frame")
    case .mailDraftCreateText: localizedDisplay("Create mail draft")
    case .gitStatus: localizedDisplay("Check Git status")
    case .gitBranch: localizedDisplay("View Git branch")
    case .gitLogSummary: localizedDisplay("Summarize Git history")
    case .gitDiffSummary: localizedDisplay("Summarize Git changes")
    case .developmentPreparePullRequestWorkflow: localizedDisplay("Prepare pull request")
    case .developmentCommitChanges: localizedDisplay("Commit changes")
    case .developmentPushBranch: localizedDisplay("Push branch")
    case .developmentCreatePullRequest: localizedDisplay("Create pull request")
    case .developmentReviewPullRequestGate: localizedDisplay("Review pull request")
    case .developmentMergePullRequest: localizedDisplay("Merge pull request")
    case .developmentRepositoryListFiles: localizedDisplay("List repository files")
    case .developmentRepositoryReadFile: localizedDisplay("Read repository file")
    case .developmentRepositoryCreateFile: localizedDisplay("Create repository file")
    case .developmentRepositoryUpdateFile: localizedDisplay("Update repository file")
    case .developmentRunVerification: localizedDisplay("Run verification")
    }
}

func localizedProjectTaskCounts(_ project: ProjectBoardProject) -> String {
    let openCount = project.tasks.filter { $0.status != .done }.count
    return localizedDisplay("%d open / %d total", openCount, project.taskCount)
}

func localizedSettingsDisplay(_ value: String) -> String {
    // Core joins these prefixes to a separate status sentence.
    for prefix in ["Smoke: ", "TTS test play failed. "] where value.hasPrefix(prefix) {
        return localizedDisplay(prefix + "%@", localizedSettingsDisplay(String(value.dropFirst(prefix.count))))
    }
    return localizedDisplay(value)
}
