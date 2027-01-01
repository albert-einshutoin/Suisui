import XCTest
@testable import SuisuiCore

final class QualitySourceContractTests: XCTestCase {
    func testPseudoVoiceOverFocusPathDocumentationAndScriptCoverTaskLifecycle() throws {
        let docs = try readPackageFile("docs/quality/accessibility-focus-paths.md")
        let script = try readPackageFile("script/check_pseudo_voiceover_paths.sh")
        let preflight = try readPackageFile("script/check_accessibility_preflight.sh")
        let projectBoard = try readProjectBoardImplementation()
        // Accessibility receipts are rendered by the composed board surface;
        // leaf extraction must not make this quality contract file-location
        // dependent.
        let projectBoardView = try [
            "Sources/SuisuiApp/Views/ProjectBoardView.swift",
            "Sources/SuisuiApp/Views/ProjectBoardDetailViews.swift",
            "Sources/SuisuiApp/Views/ProjectBoardInspectors.swift"
        ].map(readPackageFile).joined(separator: "\n\n")

        for marker in AccessibilityFocusPathRequirement.taskLifecycleAndExecution.requiredNodeIDs {
            XCTAssertTrue(docs.contains(marker), "docs must cover \(marker)")
            XCTAssertTrue(script.contains(marker), "script must check \(marker)")
        }
        for marker in AccessibilityFocusPathRequirement.todayCockpit.requiredNodeIDs {
            XCTAssertTrue(docs.contains(marker), "docs must cover Today marker \(marker)")
            XCTAssertTrue(script.contains(marker), "script must check Today marker \(marker)")
        }
        for marker in AccessibilityFocusPathRequirement.todayEmptyCockpit.requiredNodeIDs {
            XCTAssertTrue(docs.contains(marker), "docs must cover empty Today marker \(marker)")
            XCTAssertTrue(script.contains(marker), "script must check empty Today marker \(marker)")
        }

        XCTAssertTrue(preflight.contains("project-board-task-auto-execution-review"))
        XCTAssertTrue(preflight.contains("task-auto-execution-review"))
        XCTAssertTrue(preflight.contains("task-auto-execution-run-plan"))
        XCTAssertTrue(preflight.contains("Task inspector=>task-inspector"))
        XCTAssertFalse(preflight.contains("Task inspector=>project-inspector"))
        XCTAssertTrue(docs.contains("Manual VoiceOver is still required"))
        XCTAssertTrue(docs.contains("SuisuiHarnessAccessibilityAuditRunner"))
        XCTAssertTrue(docs.contains("mcp-pseudo-voiceover-focus-path"))
        XCTAssertTrue(docs.contains("requiredTaskLifecycleOperations"))
        XCTAssertTrue(docs.contains("SuisuiHarnessTaskLifecycleOperation.requiredFocusNodeIDs"))
        XCTAssertTrue(docs.contains("SuisuiHarnessScenario.requiredFocusNodeIDs(for:)"))
        XCTAssertTrue(docs.contains("SuisuiHarnessTodayCockpitOperation.requiredFocusNodeIDs"))
        XCTAssertTrue(docs.contains("SuisuiHarnessScenario.requiredTodayCockpitOperations"))
        XCTAssertTrue(docs.contains("SuisuiHarnessScenario.completeTodayCockpitOperations"))
        XCTAssertTrue(docs.contains("SuisuiHarnessScenario.missingTodayCockpitOperations()"))
        XCTAssertTrue(docs.contains("AccessibilityFocusPathRequirement.todayCockpit"))
        XCTAssertTrue(docs.contains("AccessibilityFocusPathRequirement.todayEmptyCockpit"))
        XCTAssertTrue(docs.contains("Manual P0 cockpit observations"))
        XCTAssertTrue(docs.contains("Inbox voice triage"))
        XCTAssertTrue(docs.contains("Today rail actions"))
        XCTAssertTrue(docs.contains("approvedExecution"))
        XCTAssertTrue(docs.contains("approved-execution-receipt"))
        XCTAssertTrue(docs.contains("ApprovedAutomationExecutionReceipt"))
        XCTAssertTrue(docs.contains("approvedAutomationExecutionReceipts"))
        XCTAssertTrue(docs.contains("receipt history"))
        XCTAssertTrue(docs.contains("secret-like content"))
        XCTAssertTrue(docs.contains("task-status-move-in_progress-<taskID>"))
        XCTAssertTrue(docs.contains("dynamicRequiredNodeIDPrefixes"))
        XCTAssertTrue(script.contains("dynamicRequiredNodeIDPrefixes"))
        XCTAssertTrue(script.contains("todayCockpit"))
        XCTAssertTrue(script.contains("todayEmptyCockpit"))
        for marker in [
            ".accessibilityIdentifier(\"today-workflow\")",
            ".accessibilityIdentifier(\"today-briefing-panel\")",
            ".accessibilityIdentifier(\"today-plan-summary\")",
            ".accessibilityIdentifier(\"today-focus-recommendation\")",
            ".accessibilityIdentifier(\"today-primary-action\")",
            ".accessibilityIdentifier(\"today-rail-task-detail\")",
            ".accessibilityIdentifier(\"today-rail-actions-menu\")",
            ".accessibilityIdentifier(\"today-command-capture-field\")",
            ".accessibilityIdentifier(\"today-secondary-actions-menu\")"
        ] {
            XCTAssertTrue(script.contains(marker), "Today gate must inspect \(marker)")
        }
        XCTAssertTrue(script.contains("SIDEBAR_DESTINATION_SOURCE"))
        for identifier in [
            "sidebar-destination-secretary",
            "sidebar-destination-today",
            "sidebar-destination-inbox",
            "sidebar-destination-schedule",
            "sidebar-destination-pending-actions",
            "sidebar-destination-completed",
            "sidebar-destination-projects"
        ] {
            XCTAssertTrue(script.contains(identifier), "script must check live sidebar marker \(identifier)")
        }
        XCTAssertFalse(script.contains("sidebar-destination-\\(destination.accessibilityIdentifierSuffix)"))
        XCTAssertTrue(script.contains("ProjectBoardSidebarView.swift"))
        XCTAssertFalse(script.contains("ProjectWorkflowViews.swift"))
        XCTAssertTrue(script.contains("ProjectBoardSelectionPersistence.swift"))
        XCTAssertTrue(script.contains("SuisuiHarnessTaskLifecycleOperation"))
        XCTAssertTrue(script.contains("SuisuiHarnessTodayCockpitOperation"))
        XCTAssertTrue(script.contains("requiredTodayCockpitOperations"))
        XCTAssertTrue(script.contains("requiredFocusNodeIDs"))
        XCTAssertTrue(script.contains("requiredTodayCockpitFocusNodeIDs"))
        XCTAssertTrue(script.contains("completeTaskLifecycleOperations"))
        XCTAssertTrue(script.contains("completeTodayCockpitOperations"))
        XCTAssertTrue(script.contains("missingTodayCockpitOperations"))
        XCTAssertTrue(script.contains("AccessibilityFocusPathAudit"))
        XCTAssertTrue(script.contains("--swift-test"))
        XCTAssertTrue(script.contains("swift test --filter AccessibilityFocusPathAuditTests"))
        XCTAssertTrue(script.contains("swift test --filter SuisuiHarnessTests"))
        XCTAssertTrue(projectBoard.contains("@Published public internal(set) var approvedAutomationExecutionReceipts"))
        XCTAssertTrue(projectBoard.contains("retainUnexecutedReviewedTasks"))
        XCTAssertTrue(projectBoardView.contains("approved-execution-receipt"))
        XCTAssertTrue(projectBoardView.contains("latestApprovedExecutionReceipt"))
    }

    func testPseudoVoiceOverSidebarGateFailsClosedWhenLiveModifierIsRemoved() throws {
        let script = try readPackageFile("script/check_pseudo_voiceover_paths.sh")

        for marker in [
            ".accessibilityIdentifier(accessibilityIdentifier(for: item.id))",
            #"case .secretary: "sidebar-destination-secretary""#,
            #"case .today: "sidebar-destination-today""#,
            #"case .inbox: "sidebar-destination-inbox""#,
            #"case .schedule: "sidebar-destination-schedule""#,
            #"case .pendingActions: "sidebar-destination-pending-actions""#,
            #"case .completed: "sidebar-destination-completed""#,
            #"case .projects: "sidebar-destination-projects""#
        ] {
            XCTAssertTrue(script.contains(marker), "sidebar gate must inspect \(marker)")
        }
        XCTAssertTrue(script.contains("SIDEBAR_MARKER_SELF_TEST_FIXTURE"))
        XCTAssertTrue(script.contains("missing modifier hookup"))
    }

    func testProductRoleDocumentationStatesLocalFirstReviewBeforeExecutionStrength() throws {
        let doc = try readPackageFile("docs/product/role-and-strengths.md")

        XCTAssertTrue(doc.contains("Local-first"))
        XCTAssertTrue(doc.contains("AI secretary for tasks, documents, and chores"))
        XCTAssertTrue(doc.contains("routine work intake"))
        XCTAssertTrue(doc.contains("review-before-execution"))
        XCTAssertTrue(doc.contains("MCP"))
        XCTAssertTrue(doc.contains("VoiceOver"))
        XCTAssertTrue(doc.contains("document-scoped automation"))
        XCTAssertTrue(doc.contains("complete task lifecycle harness"))
        XCTAssertTrue(doc.contains("complete document deliverable harness"))
        XCTAssertTrue(doc.contains("approved local execution"))
        XCTAssertTrue(doc.contains("status/due-date proposals"))
        XCTAssertTrue(doc.contains("preparation checklists"))
        XCTAssertTrue(doc.contains("draft artifacts"))
        XCTAssertTrue(doc.contains("release notes"))
        XCTAssertTrue(doc.contains("PR plans"))
        XCTAssertTrue(doc.contains("external-source-only"))
        XCTAssertTrue(doc.contains("task automation selection reasons"))
        XCTAssertTrue(doc.contains("priority and due-date tradeoffs"))
        XCTAssertTrue(doc.contains("source-bound document deliverables"))
        XCTAssertTrue(doc.contains("draft-only approval-gated outputs"))
        XCTAssertTrue(doc.contains("duplicate suggested output paths"))
        XCTAssertTrue(doc.contains("ProjectBoard review request"))
        XCTAssertTrue(doc.contains("priority/due/id ordering"))
        XCTAssertTrue(doc.contains("lower-priority future work ahead of urgent work"))
        XCTAssertTrue(doc.contains("document deliverables are sent as fenced redacted JSON"))
        XCTAssertNil(doc.range(of: #"sk-[A-Za-z0-9_-]{8,}"#, options: .regularExpression))
    }

    func testAISecretaryUXDirectionMapsUISamplesToIssueSeeds() throws {
        let direction = try readPackageFile("docs/product/ai-secretary-ux-direction.md")
        let issueSeeds = try readPackageFile("tasks/ProductOut-IssueSeeds.md")
        let roleDoc = try readPackageFile("docs/product/role-and-strengths.md")

        for marker in [
            "AI Secretary UX Direction",
            "AI secretary for tasks, documents, and chores",
            "ui-samples/01.png",
            "ui-samples/02.png",
            "ui-samples/03.png",
            "ui-samples/04.png",
            "ui-samples/05.png",
            "ui-samples/06.png",
            "ui-samples/07.png",
            "Today command bar",
            "Inbox intake",
            "Document draft studio",
            "Secretary queue",
            "contextual Inspector or Review surface",
            "review-before-execution",
            "VoiceOver task listing",
            "local-first"
        ] {
            XCTAssertTrue(direction.contains(marker), "AI secretary direction must include \(marker)")
        }

        for marker in [
            "## AI Secretary UX Lane",
            "AS-001",
            "Task and document intake",
            "AS-002",
            "Document draft studio",
            "AS-003",
            "Secretary queue",
            "AS-004",
            "Contextual assistant surface",
            "AS-005",
            "Schedule and external-write review",
            "AS-006",
            "Done recap and follow-up suggestions",
            "AS-007",
            "Settings readiness for secretary work"
        ] {
            XCTAssertTrue(issueSeeds.contains(marker), "issue seeds must include AI secretary item \(marker)")
        }

        XCTAssertTrue(roleDoc.contains("AI secretary for tasks, documents, and chores"))
        XCTAssertTrue(roleDoc.contains("routine work intake"))
        XCTAssertNil(direction.range(of: #"sk-[A-Za-z0-9_-]{8,}"#, options: .regularExpression))
        XCTAssertNil(issueSeeds.range(of: #"sk-[A-Za-z0-9_-]{8,}"#, options: .regularExpression))
    }

    func testMVP0SurfaceInventoryClassifiesFunctionsAndPhaseHandoffs() throws {
        let inventory = try readPackageFile("docs/ux/information-architecture.md")
        let tableHeader = "| Product group | Function decisions and exact owners | Domain authority |"

        let tableStart = try XCTUnwrap(inventory.range(of: tableHeader))
        let tableLines = inventory[tableStart.lowerBound...].split(separator: "\n")
        let productRows = tableLines.dropFirst(2).prefix { $0.hasPrefix("|") }

        XCTAssertEqual(productRows.count, 17)
        for row in productRows {
            let cells = row.split(separator: "|", omittingEmptySubsequences: false)
            guard cells.indices.contains(2) else {
                XCTFail("MVP0 inventory row must include a function-decision cell: \(row)")
                continue
            }
            let decisions = cells[2]

            for decision in decisions.split(separator: ";") {
                XCTAssertNotNil(
                    decision.range(
                        of: #"`\[(reuse|move|change|add|remove) → [^]]+\.swift[^]]*\]`"#,
                        options: .regularExpression
                    ),
                    "Every MVP0 function needs an action and exact Swift owner: \(decision)"
                )
            }
        }

        for marker in [
            "Undo `[reuse → BoardOperationUndo.swift + ProjectBoard.swift]`",
            "related material `[move → ProjectWorkflowInboxView.swift → ProjectBoardInspectors.swift]`",
            "Blocked `[add → SmartLists.swift]`",
            "Week view `[reuse → ProjectWorkflowScheduleView.swift + ScheduleTimelineGeometry.swift]`",
            "Calendar apply handoff to Review `[move → ProjectWorkflowScheduleView.swift → ProjectWorkflowAssistantQueueView.swift]`",
            "Apple Calendar readiness detail `[move → SettingsStatusOverviewView.swift → SettingsView.swift]`",
            "Google Calendar auth/disconnect, calendar selection, and live sync `[reuse → SettingsSyncFeatureView.swift]` under Advanced/Post-MVP #434",
            "Overdue summary `[reuse → MenuBarSummary.swift + MenuBarPanel.swift]`",
            "### Phase handoff candidates",
            "AssistantQueueExecutionTests",
            "LocalTriageTests",
            "VoiceCaptureViewModelTests",
            "ProjectBoardStoreTests",
            "ProjectBoardPrimaryNavigationTests",
            "check_security_regressions.sh"
        ] {
            XCTAssertTrue(inventory.contains(marker), "MVP0 surface inventory must include \(marker)")
        }

        XCTAssertFalse(inventory.contains("| Settings: Calendar | Google Calendar auth/disconnect"))
    }

    func testProductOutPhasePlanDefinesReleaseLaunchAndLearningGates() throws {
        let readme = try readPackageFile("tasks/README.md")
        let phase15 = try readPackageFile("tasks/Phase15-ProductOutReleaseCandidate.md")
        let phase16 = try readPackageFile("tasks/Phase16-PublicAlphaLaunchOperations.md")
        let phase17 = try readPackageFile("tasks/Phase17-PostLaunchLearningLoop.md")

        for marker in [
            "[Phase 15: Product-Out Release Candidate](./Phase15-ProductOutReleaseCandidate.md)",
            "[Phase 16: Public Alpha Launch Operations](./Phase16-PublicAlphaLaunchOperations.md)",
            "[Phase 17: Post-Launch Learning Loop](./Phase17-PostLaunchLearningLoop.md)"
        ] {
            XCTAssertTrue(readme.contains(marker), "phase map must route \(marker)")
        }

        for marker in [
            "Product Bar",
            "P15-001",
            "release-candidate source commit",
            "manual VoiceOver",
            "competitor hands-on",
            "signed, notarized, stapled",
            "Gemini free-tier live smoke",
            "Keychain access prompt",
            "Exit Gate"
        ] {
            XCTAssertTrue(phase15.contains(marker), "Phase15 must close \(marker)")
        }

        for marker in [
            "Product Bar",
            "P16-001",
            "first-run onboarding",
            "permission education",
            "public alpha checklist",
            "feedback intake",
            "support runbook",
            "privacy boundary",
            "Exit Gate"
        ] {
            XCTAssertTrue(phase16.contains(marker), "Phase16 must launch with \(marker)")
        }

        for marker in [
            "Product Bar",
            "P17-001",
            "post-launch",
            "crash/error triage",
            "usage feedback",
            "roadmap",
            "OSS contribution",
            "release cadence",
            "Exit Gate"
        ] {
            XCTAssertTrue(phase17.contains(marker), "Phase17 must operate \(marker)")
        }

        for phase in [phase15, phase16, phase17] {
            XCTAssertTrue(phase.contains("Tests First"))
            XCTAssertTrue(phase.contains("Acceptance Criteria"))
            XCTAssertTrue(phase.contains("Non-goals"))
            XCTAssertNil(phase.range(of: #"sk-[A-Za-z0-9_-]{8,}"#, options: .regularExpression))
        }
    }

    func testProductOutIssueSeedsEnumerateImplementableFeaturesByPhase() throws {
        let readme = try readPackageFile("tasks/README.md")
        let issueSeeds = try readPackageFile("tasks/ProductOut-IssueSeeds.md")

        XCTAssertTrue(readme.contains("[Product-Out Issue Seeds](./ProductOut-IssueSeeds.md)"))

        for marker in [
            "## Phase 15 Issue Seeds",
            "P15-001",
            "Product-out gap ledger",
            "Manual VoiceOver task-listing evidence",
            "Keychain prompt hardening",
            "Gemini free-tier live task-list smoke",
            "Release machine signing/notarization/Sparkle proof",
            "## Phase 16 Issue Seeds",
            "P16-001",
            "First-run onboarding",
            "Permission education",
            "Redacted diagnostics export",
            "Public alpha release channel",
            "## Phase 17 Issue Seeds",
            "P17-001",
            "Post-launch issue triage",
            "Crash/error triage without secret leakage",
            "Primary workflow regression intake",
            "Provider cost and reliability learning"
        ] {
            XCTAssertTrue(issueSeeds.contains(marker), "Issue seed index must include \(marker)")
        }

        for requiredColumn in [
            "| Issue | Implementable feature | Primary files | Tests first | Acceptance |",
            "Labels:",
            "Suggested order:"
        ] {
            XCTAssertTrue(issueSeeds.contains(requiredColumn), "Issue seed index must expose \(requiredColumn)")
        }

        XCTAssertNil(issueSeeds.range(of: #"sk-[A-Za-z0-9_-]{8,}"#, options: .regularExpression))
    }

    func testProductOutGapLedgerClassifiesReleaseCloseoutWork() throws {
        let ledger = try readPackageFile("docs/release/product-out-gap-ledger.md")
        let phase15 = try readPackageFile("tasks/Phase15-ProductOutReleaseCandidate.md")

        for marker in [
            "# Product-Out Gap Ledger",
            "Release candidate source commit",
            "Blocker",
            "Accepted Risk",
            "Deferred",
            "Google Calendar live sync",
            "Local OSS TTS packaged runtime",
            "Daily Planning VoiceOver closeout",
            "Competitor hands-on benchmark",
            "Release machine signing, notarization, Sparkle",
            "UI evidence refresh",
            "Owner",
            "Implementation status",
            "Release gate status",
            "Reproduction / verifier",
            "Next action",
            "Known limitations link",
            "Phase16/17 handoff",
            "Closed Lanes",
            "Implementation complete",
            "Evidence pending"
        ] {
            XCTAssertTrue(ledger.contains(marker), "Product-out gap ledger must include \(marker)")
        }

        for issueLink in [
            "https://github.com/albert-einshutoin/suisui/issues/3",
            "https://github.com/albert-einshutoin/suisui/issues/11",
            "https://github.com/albert-einshutoin/suisui/issues/14",
            "https://github.com/albert-einshutoin/suisui/issues/23",
            "https://github.com/albert-einshutoin/suisui/issues/244",
            "https://github.com/albert-einshutoin/suisui/issues/245",
            "https://github.com/albert-einshutoin/suisui/issues/246",
            "https://github.com/albert-einshutoin/suisui/issues/12"
        ] {
            XCTAssertTrue(ledger.contains(issueLink), "Product-out gap ledger must link \(issueLink)")
        }

        XCTAssertTrue(phase15.contains("Product-out gap ledger"))
        XCTAssertNil(ledger.range(of: #"sk-[A-Za-z0-9_-]{8,}"#, options: .regularExpression))
        XCTAssertNil(ledger.range(of: #"/Users/[^` ]+"#, options: .regularExpression))
    }

    func testGoogleCalendarLiveSyncEvidenceRequiresRealOAuthAndApprovedWriteProof() throws {
        let script = try readPackageFile("script/create_google_calendar_live_evidence.sh")
        let ledger = try readPackageFile("docs/release/product-out-gap-ledger.md")
        let phase15 = try readPackageFile("tasks/Phase15-ProductOutReleaseCandidate.md")
        let runbook = try readPackageFile("docs/release/manual-unblockers.md")

        for marker in [
            "docs/release/evidence/google-calendar-live-sync.md",
            "This script records evidence from a real Google Calendar OAuth live sync pass.",
            "OAuth consent completed",
            "Writable calendar list loaded",
            "Approved sync created a Google Calendar event",
            "Rerun skipped the already-linked task",
            "OAuth tokens stayed in Keychain",
            "reject_placeholder",
            "require_clean_tracked_tree",
            "--validate-only",
            "--force",
            "Generated by: script/create_google_calendar_live_evidence.sh"
        ] {
            XCTAssertTrue(script.contains(marker), "Google Calendar live evidence script must include \(marker)")
        }

        for forbidden in [
            "--access-token",
            "--refresh-token",
            "--api-key",
            "GOOGLE_API_KEY",
            "GOOGLE_ACCESS_TOKEN",
            "GOOGLE_REFRESH_TOKEN"
        ] {
            XCTAssertFalse(script.contains(forbidden), "Google Calendar live evidence must not accept raw secret input: \(forbidden)")
        }

        XCTAssertTrue(ledger.contains("script/create_google_calendar_live_evidence.sh"))
        XCTAssertTrue(phase15.contains("Google Calendar live sync evidence"))
        XCTAssertTrue(runbook.contains("## Deferred: Google Calendar live sync"))
        XCTAssertTrue(runbook.contains("does not block Public Alpha"))
        XCTAssertTrue(runbook.contains("Run the same sync again and confirm Suisui skips the already-linked task"))
        XCTAssertNil(script.range(of: #"sk-[A-Za-z0-9_-]{8,}"#, options: .regularExpression))
    }

    func testPublicAlphaExplicitlyDefersGoogleCalendarLiveSyncAcrossReleaseSources() throws {
        let ledger = try readPackageFile("docs/release/product-out-gap-ledger.md")
        let publicAlpha = try readPackageFile("docs/release/public-alpha.md")
        let publicAlphaJapanese = try readPackageFile("docs/release/public-alpha-ja.md")
        let readme = try readPackageFile("README.md")
        let readmeJapanese = try readPackageFile("README.ja.md")
        let phase15 = try readPackageFile("tasks/Phase15-ProductOutReleaseCandidate.md")
        let readiness = try readPackageFile("script/release_readiness_report.sh")

        XCTAssertTrue(ledger.contains("| Google Calendar live sync | Public Alpha excludes external SaaS sync"))
        XCTAssertTrue(ledger.contains("issues/434"))
        XCTAssertFalse(ledger.contains("| Google Calendar live sync | [#3]"))
        XCTAssertTrue(publicAlpha.contains("Google Calendar OAuth/live sync is not a supported Public Alpha workflow"))
        XCTAssertTrue(publicAlphaJapanese.contains("Google CalendarのOAuth/live syncはPublic Alphaのサポート対象ではありません"))
        XCTAssertTrue(readme.contains("Google Calendar OAuth/live sync remains an experimental foundation"))
        XCTAssertTrue(readmeJapanese.contains("Google CalendarのOAuth/live syncは実験的な基盤"))
        XCTAssertTrue(phase15.contains("Google Calendar live proofはPublic Alpha blockerから外し、#434へdefer"))
        XCTAssertTrue(readiness.contains("Google Calendar live sync is deferred to post-alpha issue #434"))
        XCTAssertFalse(readiness.contains("keep Google Calendar live sync, local OSS TTS"))
    }

    func testCursorNotionCompetitiveResponseDefinesAccelerationLane() throws {
        let response = try readPackageFile("docs/product/cursor-notion-competitive-response.md")
        let issueSeeds = try readPackageFile("tasks/ProductOut-IssueSeeds.md")

        for marker in [
            "Cursor / Notion Competitive Response",
            "2026-06-25",
            "https://cursor.com/ja/blog/notion",
            "Threat Summary",
            "Suisui Counter-Position",
            "Acceleration Lane",
            "Agent work request handoff",
            "remote MCP context pack",
            "streaming progress and resumable runs",
            "review-before-execution",
            "VoiceOver task listing",
            "Local-first"
        ] {
            XCTAssertTrue(response.contains(marker), "competitive response must include \(marker)")
        }

        for marker in [
            "## Cursor/Notion Acceleration Lane",
            "CN-001",
            "Cursor/Notion response battlecard",
            "CN-002",
            "Agent work request handoff packet",
            "CN-003",
            "Remote MCP context pack",
            "CN-004",
            "Streaming progress and resumable run log",
            "CN-005",
            "VoiceOver-first agent queue"
        ] {
            XCTAssertTrue(issueSeeds.contains(marker), "issue seeds must include acceleration item \(marker)")
        }

        XCTAssertNil(response.range(of: #"sk-[A-Za-z0-9_-]{8,}"#, options: .regularExpression))
        XCTAssertNil(issueSeeds.range(of: #"sk-[A-Za-z0-9_-]{8,}"#, options: .regularExpression))
    }

    func testManualToAutomatedRegressionBridgeDocumentsManualGateBackstops() throws {
        let doc = try readPackageFile("docs/quality/manual-to-automated-regression.md")

        for requiredSection in [
            "## Manual VoiceOver",
            "## Competitor Hands-On",
            "## Document Automation",
            "## Release Machine",
            "## Manual Finding Intake",
            "## Failure Note Contract"
        ] {
            XCTAssertTrue(doc.contains(requiredSection), "manual bridge doc must include \(requiredSection)")
        }

        for requiredMarker in [
            "manual-only",
            "automation-backlog",
            "Follow-up source/test link",
            "Blocker observed",
            "docs/release/evidence/accessibility-voiceover.md",
            "docs/release/evidence/competitor-hands-on.md",
            "packaging/release-evidence.json",
            "script/check_accessibility_preflight.sh --runtime",
            "script/check_runtime_accessible_crud_smoke.sh",
            "script/verify_release_environment.sh",
            "Tests/SuisuiCoreTests/AppExperienceSourceTests.swift",
            "Tests/SuisuiCoreTests/DocumentScopedAutomationTests.swift",
            "Tests/SuisuiCoreTests/ReleasePipelineTests.swift",
            "SuisuiHarnessScenario.requiredDocumentDeliverableKinds",
            "SuisuiHarnessDocumentAutomationRunner",
            "duplicate suggested output paths",
            "SuisuiHarnessAccessibilityAuditRunner",
            "ApprovedAutomationExecutionReceipt",
            "approved-execution-receipt",
            "tasks/Phase14-QualityRegressionHardening.md"
        ] {
            XCTAssertTrue(doc.contains(requiredMarker), "manual bridge doc must route \(requiredMarker)")
        }

        XCTAssertNil(doc.range(of: #"sk-[A-Za-z0-9_-]{8,}"#, options: .regularExpression))
    }

    func testAccessibilityIdentifierGuidelinesDefineStableComponentNaming() throws {
        let doc = try readPackageFile("docs/quality/accessibility-identifiers.md")
        let phase = try readPackageFile("tasks/Phase14-QualityRegressionHardening.md")

        for marker in [
            "## Naming Contract",
            "screen-area-action",
            "dynamic suffix",
            "project-board",
            "inbox",
            "today",
            "settings",
            "task-inspector-save",
            "sidebar-destination-<destination>",
            "workflow-task-row-<taskID>",
            "settings-task-auto-execution-toggle",
            "settings-task-auto-execution-urgent-cooldown",
            "Required for new interactive components",
            "Do not encode user-provided content, secrets, or filesystem paths"
        ] {
            XCTAssertTrue(doc.contains(marker), "identifier guidelines must document \(marker)")
        }

        XCTAssertTrue(phase.contains("- [x] UI component追加時のAX identifier命名規則を定義する。"))
    }

    func testAccessibilityFocusPathsMapRuntimeSmokeMarkersToManualWorksheet() throws {
        let doc = try readPackageFile("docs/quality/accessibility-focus-paths.md")
        let candidateScript = try readPackageFile("script/prepare_voiceover_review_candidate.sh")
        let phase = try readPackageFile("tasks/Phase14-QualityRegressionHardening.md")

        for marker in [
            "## Runtime Smoke To Manual Worksheet Mapping",
            "`unlabeledButtons=0`",
            "`genericButtons=0`",
            "`crudSignals=8/8`",
            "`buttonA11ySignals=8/8`",
            "`screenSignals=8/8`",
            "`focusPathSignals=6/6`",
            "No unlabeled primary CRUD controls",
            "Project navigation",
            "Project board detail",
            "Open task",
            "Inline Task Composer",
            "Status controls",
            "Task inspector"
        ] {
            XCTAssertTrue(doc.contains(marker), "focus path doc must map \(marker)")
            XCTAssertTrue(candidateScript.contains(marker), "worksheet generator must map \(marker)")
        }

        XCTAssertTrue(phase.contains("- [x] Manual VoiceOver worksheetとruntime AX smokeの項目を対応付ける。"))
        XCTAssertTrue(candidateScript.contains("local suggestion apply, automation review, approved execution"))
        XCTAssertTrue(doc.contains("approved execution"))
        XCTAssertFalse(candidateScript.contains("complete/archive"))
    }

    func testPhase14AccessibilityAcceptanceIsBackedByAutomatedContracts() throws {
        let phase = try readPackageFile("tasks/Phase14-QualityRegressionHardening.md")
        let accessibilityPreflight = try readPackageFile("script/check_accessibility_preflight.sh")
        let runtimeWorkflow = try readPackageFile("script/check_runtime_workflow_smoke.sh")
        let focusPaths = try readPackageFile("docs/quality/accessibility-focus-paths.md")

        for marker in [
            "crudSignals=",
            "buttonA11ySignals=",
            "screenSignals=",
            "focusPathSignals=",
            "runtime AX smoke is missing primary button label or help",
            "runtime AX smoke is missing workflow screen entry labels or help"
        ] {
            XCTAssertTrue(accessibilityPreflight.contains(marker), "preflight must enforce \(marker)")
        }

        XCTAssertTrue(runtimeWorkflow.contains("project_task_crud"))
        XCTAssertTrue(runtimeWorkflow.contains("inbox_triage"))
        XCTAssertTrue(runtimeWorkflow.contains("today_complete"))
        XCTAssertTrue(runtimeWorkflow.contains("settings_save"))
        XCTAssertTrue(focusPaths.contains("Runtime Smoke To Manual Worksheet Mapping"))
        XCTAssertTrue(phase.contains("- [x] Mouse、keyboard、VoiceOver前提のAX pathで主要CRUD入口が検出できる。"))
        XCTAssertTrue(phase.contains("- [x] 手動VoiceOver前に明らかなlabel/focus漏れを自動検出できる。"))
    }

    func testQualityStatusDashboardScriptAndSnapshotDocumentQualityGates() throws {
        let script = try readPackageFile("script/quality_status_report.sh")
        let status = try readPackageFile("docs/quality/status.md")
        let releaseReadiness = try readPackageFile("script/release_readiness_report.sh")
        let riskMap = try readPackageFile("docs/quality/regression-risk-map.md")

        for marker in [
            "tasks/Phase14-QualityRegressionHardening.md",
            "docs/quality/regression-risk-map.md",
            "docs/release/evidence/ui-screenshots.md",
            "docs/release/evidence/mcp-inspector.md",
            "docs/release/evidence/accessibility-voiceover.md",
            "docs/release/evidence/competitor-hands-on.md"
        ] {
            XCTAssertTrue(script.contains(marker), "quality status script must read \(marker)")
            XCTAssertTrue(status.contains(marker), "quality status snapshot must mention \(marker)")
        }

        XCTAssertTrue(script.contains("SUISUI_QUALITY_STATUS_FILE"))
        XCTAssertTrue(script.contains("script/check_layout_stability_smoke.sh"))
        XCTAssertTrue(status.contains("script/check_layout_stability_smoke.sh"))
        XCTAssertTrue(script.contains("script/check_visual_regression_smoke.sh"))
        XCTAssertTrue(status.contains("script/check_visual_regression_smoke.sh"))
        XCTAssertTrue(script.contains("## Gate Classification"))
        XCTAssertTrue(status.contains("## Gate Classification"))
        XCTAssertTrue(status.contains("Lightweight PR gate"))
        XCTAssertTrue(status.contains("Focused tests"))
        XCTAssertTrue(status.contains("Runtime smoke"))
        XCTAssertTrue(status.contains("Visual smoke"))
        XCTAssertTrue(status.contains("Manual evidence"))
        XCTAssertTrue(status.contains("Release readiness handoff"))
        XCTAssertTrue(script.contains("script/release_readiness_report.sh"))
        XCTAssertTrue(status.contains("script/release_readiness_report.sh"))
        XCTAssertTrue(releaseReadiness.contains("Quality status dashboard"))
        XCTAssertTrue(releaseReadiness.contains("script/quality_status_report.sh"))
        XCTAssertTrue(releaseReadiness.contains("quality triage aid, not release evidence"))
        XCTAssertTrue(status.contains("## Next Quality Gaps"))
        XCTAssertTrue(status.contains("## Unfinished Phase14 Items"))
        XCTAssertTrue(status.contains("## Open Risk Items"))
        XCTAssertTrue(status.contains("## Verification Commands"))
        XCTAssertTrue(status.contains("`./script/check_automated_release_preflight.sh`"))
        XCTAssertTrue(status.contains("git rev-parse --short=8 HEAD"))
        XCTAssertNil(status.range(of: #"automated-release-preflight-[[:xdigit:]]{7,}\.md"#, options: .regularExpression))
        XCTAssertTrue(status.range(of: #"SUISUI_AUTOMATED_PREFLIGHT_EVIDENCE_FILE=.* ./script/release_readiness_report\.sh"#, options: .regularExpression) != nil)
        XCTAssertNil(status.range(of: #"SUISUI_AUTOMATED_PREFLIGHT_EVIDENCE_FILE=.* ./script/check_automated_release_preflight\.sh"#, options: .regularExpression))
        XCTAssertFalse(riskMap.contains("Coverage: open。"))
        XCTAssertNil(status.range(of: #"sk-[A-Za-z0-9_-]{8,}"#, options: .regularExpression))
    }

    func testSecurityRegressionScriptCoversArtifactsAndSecretTaxonomy() throws {
        let script = try readPackageFile("script/check_security_regressions.sh")
        let gitignore = try readPackageFile(".gitignore")
        let phase = try readPackageFile("tasks/Phase14-QualityRegressionHardening.md")

        for marker in [
            "Tests/SuisuiCoreTests/Fixtures",
            "docs/release/evidence",
            "docs/release/evidence/ui-screenshots",
            "packaging",
            "TOKEN_PATTERNS",
            "sk-[A-Za-z0-9_-]",
            "xox[baprs]-",
            "ghp_",
            "github_pat_",
            "AIza",
            "AKIA",
            "PRIVATE KEY",
            "OAUTH",
            "MCP",
            "NOTARY",
            "RAW_SECRET_DENYLIST",
            "SUISUI_SECURITY_SCAN_INCLUDE_TMP"
        ] {
            XCTAssertTrue(script.contains(marker), "security regression script must cover \(marker)")
        }

        XCTAssertTrue(gitignore.contains("/.tmp/"))
        XCTAssertTrue(phase.contains("- [x] secret-like patternがtest fixture、screenshot metadata、release evidenceに出たら失敗するscanを追加する。"))
        XCTAssertTrue(phase.contains("- [x] Runtime smoke artifact directoryが `.gitignore` 対象であることをテストする。"))
        XCTAssertTrue(phase.contains("- [x] Keychain referenceとraw secretの区別をsource testで固定する。"))
    }

    func testVisualEvidenceContractExcludesUnmaskedSecretInputScreens() throws {
        let visualDoc = try readPackageFile("docs/quality/visual-baselines.md")
        let evidenceDoc = try readPackageFile("docs/release/evidence/ui-screenshots.md")
        let captureScript = try readPackageFile("script/capture_ui_evidence.sh")
        let manifest = try readPackageFile("docs/quality/visual-baseline-manifest.json")
        let phase = try readPackageFile("tasks/Phase14-QualityRegressionHardening.md")

        for marker in [
            "Secret input screens are excluded from the default visual baseline manifest.",
            "Only masked SecureField state may be captured",
            "masked SecureField",
            "API keys and provider tokens are not read, written, logged, rendered, or captured unmasked"
        ] {
            XCTAssertTrue(visualDoc.contains(marker), "visual baseline doc must mention \(marker)")
            XCTAssertTrue(evidenceDoc.contains(marker), "screenshot evidence doc must mention \(marker)")
            XCTAssertTrue(captureScript.contains(marker), "capture script must write \(marker)")
        }

        XCTAssertNil(manifest.range(of: #"(?i)(api[-_ ]?key|secret|token)"#, options: .regularExpression))
        XCTAssertTrue(phase.contains("- [x] Screenshotは必要最小限にし、secret入力画面を撮る場合はmask状態を検証する。"))
    }

    func testFlakeTriageRequiresOwnedReasonedExpiringQuarantineEntries() throws {
        let triage = try readPackageFile("docs/quality/test-triage.md")
        let quarantine = try readPackageFile("docs/quality/flake-quarantine.md")
        let releaseReport = try readPackageFile("script/release_readiness_report.sh")
        let status = try readPackageFile("docs/quality/status.md")
        let phase = try readPackageFile("tasks/Phase14-QualityRegressionHardening.md")

        for category in [
            "build",
            "assertion",
            "crash",
            "timing",
            "environment",
            "manual gate"
        ] {
            XCTAssertTrue(triage.contains(category), "test triage doc must classify \(category)")
        }

        for marker in [
            "owner",
            "reason",
            "expiry",
            "minimal reproduction command",
            "No indefinite quarantine",
            "automation-backlog"
        ] {
            XCTAssertTrue(quarantine.contains(marker), "flake quarantine doc must require \(marker)")
            XCTAssertTrue(triage.contains(marker), "test triage doc must route \(marker)")
        }

        XCTAssertTrue(releaseReport.contains("write_failure_triage_actions"))
        XCTAssertTrue(releaseReport.contains("minimal reproduction command"))
        XCTAssertTrue(releaseReport.contains("failure_reproduction_command"))
        XCTAssertTrue(status.contains("docs/quality/flake-quarantine.md"))
        XCTAssertTrue(phase.contains("- [x] Flake quarantine listが空でない場合、owner/reason/expiryが必要なことをテストする。"))
        XCTAssertTrue(phase.contains("- [x] `docs/quality/test-triage.md` にfailure categoryを書く。"))
        XCTAssertTrue(phase.contains("- [x] `docs/quality/flake-quarantine.md` を作り、期限付きでしかskipできない運用にする。"))
        XCTAssertTrue(phase.contains("- [x] 失敗時は最小再現コマンドをaction summaryに出す。"))
        XCTAssertTrue(phase.contains("- [x] フレークを無期限skipできない。"))
        XCTAssertTrue(phase.contains("- [x] 失敗分類がbuild / assertion / crash / timing / environment / manual gateに分かれる。"))
    }

    func testGitignoreKeepsLocalAgentArtifactsAndRuntimeEvidenceOutOfSource() throws {
        let gitignore = try readPackageFile(".gitignore")

        XCTAssertTrue(gitignore.contains(".codex/hooks.json"))
        XCTAssertTrue(gitignore.contains(".opencode/"))
        XCTAssertTrue(gitignore.contains("/.tmp/"))
        XCTAssertTrue(gitignore.contains("/ui-samples/"))
    }

    private func readPackageFile(_ relativePath: String) throws -> String {
        let url = packageRoot().appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func packageRoot() -> URL {
        var url = URL(fileURLWithPath: #filePath)
        while url.pathComponents.count > 1 {
            url.deleteLastPathComponent()
            if FileManager.default.fileExists(atPath: url.appendingPathComponent("Package.swift").path) {
                return url
            }
        }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    }
}
