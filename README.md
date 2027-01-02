<div align="center">
  <img src="packaging/Suisui-AppIcon-1024.png" alt="Suisui logo" width="180">
  <h1>Suisui</h1>
  <p><strong>Speak it. Review it. Move it.</strong></p>
  <p>A local-first AI secretary and personal project manager for macOS.</p>
</div>

[日本語版 README](README.ja.md)

Suisui turns voice or text into reviewable projects, tasks, schedules, reminders, and local work artifacts. It keeps the user in control: proposed changes are shown first and only approved actions are executed.

Suisui is currently preparing its first public alpha for individual developers, creators, freelancers, and small-business operators who want to manage planning, deadlines, deliverables, and follow-up in one place.

![Suisui public alpha preview](docs/assets/screenshots/suisui-alpha-preview.svg)

## Public Alpha

The current release target is the **Personal MVP**: a dependable local-first loop for one person to capture, review, organize, and follow up on work. The later **Business MVP** adds organizations, roles, shared policy, knowledge integrations, and audit export without blocking the first personal release.

## MVP Scope

The public alpha focuses on the macOS app, local work management, approval-first AI assistance, Apple service adapters, reviewed file creation, and release-quality safety checks. See the [roadmap](docs/product/roadmap.md) for the boundary between Personal MVP, personal automation and sync, and Business MVP.

## Get Started in 5 Minutes

### Requirements

- Apple Silicon Mac
- macOS 14 or later
- Xcode Command Line Tools or Xcode
- Git

### Build and Launch

```sh
git clone https://github.com/albert-einshutoin/Suisui.git
cd Suisui
./script/build_and_run.sh
```

To launch the app with the product-path smoke check:

```sh
./script/build_and_run.sh --verify
```

After launch, type a request in the field at the bottom of the window and press **Ask**, or press `⌘J` to open the conversation and speak. Review the proposed plan, edit it if needed, and approve only the actions you want Suisui to perform. **Today** shows the next step, and **Pending Actions** holds everything that waits for your approval.

Suisui follows the macOS language by default. You can pin the app to English or Japanese from **Settings > Appearance > Language**.

## Independent products

Suisui owns the user interface, permissions, storage and external actions. Eight independent products make specific decisions from the data the host provides. The [responsibility map](docs/architecture/products/README.md) links to their repositories, contracts and roadmaps. The [integration tests](docs/architecture/products/noodle-takt.md#integration) exercise both embedded and standalone implementations.

## Product Areas

- **Today** — see the next step, answer what waits for you, and work through today's list.
- **Schedule** — review plans, workload, and calendar items on a timeline.
- **Projects** — open project boards and Smart Lists.
- **Secretary** — talk or type beside any screen, and review the proposed Action Plan.
- **More** — the full lists: Inbox, Pending Actions, Completed, and Automation Activity, plus import, export, and sync.
- **Settings** — configure AI, speech, integrations, MCP, permissions, appearance, and language.

## Core Workflow

1. Enter a request such as “Prepare the release by next Friday.”
2. Suisui asks for missing details and drafts a project, tasks, and due dates.
3. Review the content, destination, schedule, and operations that would run.
4. Edit the proposal or approve it.
5. Only approved actions are written to local data or permitted services.

## What Suisui Can Do

- Create Action Plans from voice or text.
- Move from capture to review to finished work without leaving Today.
- Review AI proposals before changing projects or tasks.
- Draft Apple Calendar, Reminders, and Notifications actions within granted permissions.
- Create Markdown deliverables in reviewed local destinations without silently overwriting files.
- Surface overdue work, workload, and follow-up candidates.
- Record redacted local audit history and execution receipts.
- Register local external MCP servers with explicit tool permissions, review gates, and audit history.
- Support Japanese and English UI.
- Provide a read-only `suisui-cli` for local inspection and diagnostics.

## Setup

### AI Provider

Choose a provider in **Settings > AI** and save your API key. Secrets are stored in macOS Keychain and must not be written in plaintext to logs, SQLite, UserDefaults, fixtures, screenshots, or crash reports.

### Speech

- **STT:** choose on-device Apple Speech with no API key, OpenAI Transcribe, or a configured whisper.cpp runtime and compatible local model.
- **TTS:** choose macOS System Speech with no model download, or configure Kokoro and a compatible local model.
- Speech models are not bundled. Select their file or directory from Settings.
- Secretary voice capture requires microphone permission from macOS.

### Apple Services and Integrations

Calendar, Reminders, and Notifications require the corresponding macOS permissions. Suisui does not run an operation when permission is missing and instead explains what needs to be enabled.

Advanced connector and MCP foundations are present, but support depends on the configured runtime, credentials, and the explicit review boundary. Google Calendar OAuth/live sync remains an experimental foundation, is not a supported Public Alpha workflow, and is tracked for post-alpha validation in [#434](https://github.com/albert-einshutoin/Suisui/issues/434).

## Known Limitations

- Team accounts, organizations, roles, and shared workspaces are not implemented.
- Multi-device cloud sync is not part of the public alpha.
- General SaaS connections such as GitHub, Gmail, Slack, Google Drive, and Notion are not enabled as supported public-alpha integrations.
- Google Calendar OAuth/live sync is not supported in Public Alpha; use the Apple Calendar adapter for the supported calendar workflow.
- Full-text RAG and large knowledge indexes are out of scope for the alpha.
- Automatic email sending, Slack posting, and destructive file operations are not supported.
- Local STT/TTS models must be installed separately.

### Today integrations and permissions

Today keeps external activity read-only and fail-closed. WeatherKit builds must
ship the WeatherKit entitlement and the localized
`NSLocationWhenInUseUsageDescription`; the app displays Apple Weather legal
attribution and never persists a location history. A denied location request is
shown separately from an authorization request that is still pending.

Google Calendar OAuth currently exposes the existing approval-gated write
boundary only. The required scope is
`https://www.googleapis.com/auth/calendar.events`; tokens remain in Keychain,
and no Calendar event is written without an explicit review approval. Today
does not invent event titles or counts when a read provider is unavailable.

Slack is intentionally not a supported runtime feed in this release. There is
no Slack token, message-body ingestion, unread/mention read, allowlist, or
rate-limit bypass in the product. The Today card therefore stays “Not
connected” until a separately reviewed read-only provider with an explicit
workspace allowlist and bounded polling policy is added.
- AI-backed features require your provider credentials and network access.
- Developer ID signing, notarization, and Sparkle publishing require release-machine credentials.
- Automated accessibility checks do not replace the manual VoiceOver pass required for each release candidate.
- Competitor hands-on research is advisory for Public Alpha readiness. Pending research is reported as `ready_with_advisories`; it does not replace or weaken distribution, security, runtime, data-integrity, or accessibility gates.

Implementation complete, runtime verified, and release ready are separate states. See the [Release Checklist](docs/release/checklist.md) for the current gates and remaining manual work.

## Platform Status

The shipped product surface is the macOS app. The Swift package also contains `SuisuiCore`, `SuisuiiOS`, and `SuisuiWeb` foundations so future clients can reuse platform-neutral task and sync contracts. These modules are foundations, not a claim that standalone iOS or web apps are publicly available.

See the [multiplatform direction](docs/product/multiplatform-automation.md), [roadmap](docs/product/roadmap.md), and [technical baseline](docs/tech_stack.md).

## Development

Suisui follows GitHub Flow and TDD. Start work from an up-to-date `main` branch and use a short-lived feature branch:

```sh
git switch main
git pull --ff-only
git switch -c feature/short-name
```

Run the shared verification entry points:

```sh
./scripts/ci.sh
./script/build_and_run.sh --verify
swift build --product suisui-cli
.build/debug/suisui-cli --help
```

`./scripts/ci.sh` is the non-GUI verification entry point used locally and in GitHub Actions. `./script/build_and_run.sh --verify` launches the normal Project Board with isolated test state and verifies the owned window, accessibility surface, and product markers. Recovery-only diagnostics are not product or release proof.

Contributor guidance is in [CONTRIBUTING.md](CONTRIBUTING.md). Product and engineering documents are indexed from [docs/README.md](docs/README.md).

## Privacy and Security

Suisui is local-first. Project data stays on the Mac unless the user chooses an AI provider or connector. Context sent outside the Mac is scoped and redacted, and write operations remain approval-gated.

See [SECURITY.md](SECURITY.md) and [Privacy & Security](docs/release/privacy-security.md). Please report public-alpha feedback through [GitHub Issues](https://github.com/albert-einshutoin/Suisui/issues) without attaching API keys, customer data, or private project content.
