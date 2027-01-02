# Suisui Product Roadmap

This roadmap fixes the product order for the current public-alpha work: Personal MVP first, Business MVP after the personal voice-task loop is proven.

## Product Order

1. Personal MVP: a local-first voice-task loop for one user.
2. Personal automation and sync: richer personal workflows after the core loop works.
3. Business MVP: organization, governance, KnowledgeBase/RAG, QZT, Memory Pager, billing, and audit controls.

## Personal MVP

Goal: prove that a single user can speak work into Suisui and get reliable task, project, schedule, reminder, and approval state without team setup.

Core scope:

- Voice or text capture for loose work requests.
- Local OSS STT/TTS readiness where practical, with provider fallbacks kept explicit.
- Voice Command Router for task, schedule, document, and development-work intents.
- Clarification loop for missing due date, project, action scope, or execution risk.
- Inbox triage, Today planning, missed-task review, and daily follow-up.
- Local tasks/projects CRUD and calendar/reminder/notification drafts with approval.
- Personal project directory selection with scoped file create/read/update permissions.
- Assistant Queue, approval-first execution, and redacted local receipts.
- Settings readiness for provider, STT/TTS, calendar, reminders, and sync-disabled state.

Non-goals for the first personal release:

- Organizations, roles, tenant policies, and audit export are Business MVP scope.
- KnowledgeBase production connector is Business MVP scope.
- QZT-backed evidence storage is Business MVP scope.
- Memory Pager production context assembly is Business MVP scope.
- Remote task execution while the user's PC is offline is not part of the first personal release.

## Personal Automation And Sync

Goal: extend the personal loop after the core value is usable.

Scope:

- Google Calendar OAuth/runtime sync after the local calendar cockpit is reliable.
- LINE, Slack, Discord, and other connector drafts with explicit approval.
- Meeting brief generation from local related documents and prior conversation history.
- Read-aloud meeting briefs through the TTS path.
- Web and iOS sync as paid add-ons, following local-first and E2EE boundaries.
- Developer task automation from an approved project directory into branch/PR workflows.

## Business MVP

Goal: make Suisui usable for small companies where task quality depends on internal documents, governance, and shared execution policy.

Scope:

- Organization/workspace model, members, roles, and tenant-safe settings.
- Business plan entitlement, billing, and usage ledger.
- KnowledgeBase project linking and tenant-safe RAG query contract.
- QZT evidence refs for citations, receipts, and document provenance.
- Memory Pager context assembly for tasks, projects, customer docs, and meeting prep.
- Knowledge-backed task generation, decision history, and current-status summaries.
- Workspace policies for AI execution, external connectors, retention, and audit export.

## Cross-Product Boundary

Suisui should not absorb every adjacent product.

- Suisui owns voice-first task organization, approval queues, personal automation, and later business governance.
- KnowledgeBase owns small-business internal document search and web voice customer support.
- QZT owns seekable, verifiable evidence storage.
- Memory Pager owns memory extraction, ranking, retrieval, and context assembly.

The products can share identity, billing, EvidenceRef, and connector contracts, but the first Suisui MVP must remain useful without KnowledgeBase, QZT, or Memory Pager running.

## Implementation research

The [IBM research review and process tests](../architecture/products/process-evaluation.md) cover 330 distinct inputs across ten industries. P0 checks the selected tool, source, authority and final report independently. P1 replays missing and altered steps under a frozen rubric. P2 keeps automatic delegation, model changes and live savings estimates on hold pending authorized paired observations. The opt-in review trace has no write capability.

The [deliverable evaluation study](../architecture/products/deliverable-evaluation.md) separates an accurate report from completed work. P0 freezes the expected report and checks every required condition. P1 replays one change at a time, including prior successes. P2 keeps decomposition and model selection offline until fresh tasks, actual charges and paired human time support a change. A score cannot grant permission, write a file or update a production policy.

The [Cookout and Skills study](../architecture/products/cookout-decisions.md) covers P0 decision reuse, P1 targeted reminders and P2 evidence collection. The Mac task inspector stores review order locally and reserves one reminder for an unanswered choice. Timing requires explicit opt-in. The business review CLI stays read-only. Cross-device delivery still requires shared atomic reservations. The initial 249 work items have no matched review times. Compare new matched observations with independently checked outcomes, repeated questions and rework before claiming savings.

The [haro comparison and integration tests](../architecture/products/haro.md) cover repeated operations, independent diagnosis, evidence gaps, regression after a fix and time for mandatory review. Use the local checks only with independently verified inputs. Measure premature holds, repeated work and completed costs in field data before extending automatic use. Keep the experimental C ABI and Node-API bridges out of the distribution until a consuming host needs them.

The [Noodle and TAKT comparison](../architecture/products/noodle-takt.md) covers all eight products. The integration supports bounded local review steps, recovery checks, report provenance and a cost allowance for mandatory follow-up work. Keep this opt-in until field histories establish the rates of false holds, stale evidence reuse and actual costs. The host retains approval, persistence and dispatch.

The eight [independent products](../architecture/products/README.md) own language and algorithm selection for their operations. This work runs alongside the personal MVP. Swift continues to own the Apple application, approvals, state changes and recovery. See the [measured decisions and open questions](../architecture/products/language-selection.md).

The [long-running work comparison](../architecture/products/continuity.md) records the outcomes of historical cases, injected failures and local recovery costs separately. The next field evaluation needs the same eligibility rules, time horizon and budget for each cohort. Count unresolved work, human corrections, reopened cases and actual charges. An accepted command stays pending until the host can verify its effect.

The [30-day field observation](../architecture/products/field-trial.md) started on 31 December 2026. Track 247 open issues and two open pull requests separately. Check the eight product snapshots daily. Assess changes in completion and reopen status independently from agent attribution. [Reconcile finalized allocations](../architecture/products/field-trial.md#費用の帰属) against each frozen observation and keep correction time separate. Confirm lost-reply recovery on a second physical device. Leave production routing and calendar writes unchanged until independent quality, latency and document evidence support them.

1. **Reference and experiments.** Keep the v1 wire contract, failure semantics and Swift reference fixed. Run the same examples through another implementation, vary the algorithm separately and report counterexamples. Record the product decision and the host decision separately. The first comparison covered all eight products. A second language has yet to replace a complete product in the app.
2. **Candidate trials.** Take a candidate forward only for a measured bottleneck or a missing deployment capability. Declare the workload, quality floor, resource limits and material improvement before the next comparison. Include startup, conversion, validation, peak memory and distribution cost. Run proof models against the same histories as the implementation. Keep customer data and real side effects out of the trial. The [second round](../architecture/products/language-trials.md) checked Lean models for all eight products and measured MoonBit and Bend2 implementations. The [integration results](../architecture/products/packaging-v1.md#research-integration) cover two TokiGraph reads under one authorization scope and revision, replay of unresolved operations and independent CLI replacements. Keep single reads as the default. Project Board now checks a direct artifact link against its SQLite registration and current macOS workspace grant. It compares registration now and 24 hours ago. Broader workflows need their own current authorization source and revocation tests.
3. **Integration.** Before adopting a foreign build, record its source, compiler, target, dependencies, license, artifact digest and contract version independently of the current five-file Swift pin. Verify raw frames, typed results and operation-specific safety invariants. Compare one port at a time, then all selected ports together, with the same permissions and fault cases. Retain host validation. A runtime or library becomes an app dependency only after acceptance.
4. **Cutover and recovery.** Use one selected implementation per operation. A wrong authorization, lost pending operation, data exposure, invalid result or breached budget blocks adoption. Restore the previously verified version at the next safe boundary. Preserve any unsettled operation and reconcile it before considering a new attempt. Never retry a failed exchange by silently invoking the reference.

## Tracking

- Roadmap tracker: https://github.com/albert-einshutoin/suisui/issues/50
- Cross-product boundary: https://github.com/albert-einshutoin/suisui/issues/41
- Business knowledge-work milestone: https://github.com/albert-einshutoin/suisui/milestone/3
