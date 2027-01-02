# Suisui クリック導線監査

作成日: 2026-06-19

対象: 現在の SwiftUI 実装である `SuisuiApp.swift`, `ProjectBoardView.swift`, `ProjectWorkflow*View.swift`, `SettingsView.swift`, `MenuBarPanel.swift`, `VoiceCaptureView.swift` の主要操作。

## 目標

| 操作 | 目標 |
| --- | --- |
| Task作成 | 目的の画面が見えてから2クリック以内 |
| Taskステータス変更 | 1回のドラッグ、またはカード上の1ボタン |
| Project作成 | 2クリック以内 |
| Provider設定 | Settingsを開いてから2クリック以内 |
| MCP接続確認 | Settingsを開いてから2クリック以内。MCP tabはOverviewの `Show advanced settings` toggleをONにすると表示され、ON後の導線は従来通り。 |
| Sync状態確認 | Settingsを開いてから1クリック以内。Sync tabはOverviewの `Show advanced settings` toggleをONにすると表示され、ON後の導線は従来通り。 |

クリック数はマウスクリックだけを数える。入力、ドラッグ距離、スクロール距離は別の操作負荷として記録する。

## 現在の導線

| 画面 | 入口 | 現状 |
| --- | --- | --- |
| Project Board | 起動時のメインwindow、menu barの `Open Today` | `Today` / `Schedule` / `Projects` の三つをツールバーで切り替える主要画面。「今日」で始まる。 |
| Secretary（会話パネル） | 下端の入力欄の `Ask`、`⌘J`、menu barの `Secretary` | 見ている画面の横に開く、Capture → Interpret → Reviewの入口。既存のVoice/Queue経路へつながる。 |
| Schedule | ツールバーの `Schedule`、menu barの `Schedule` | 予定の確認、ローカルdraft、承認後のCalendar handoffを扱う。 |
| Pending Actions | 「More」の `Pending Actions`、menu barの `Pending` | 承認、却下、復旧の全件を扱う。一件ずつの返事はTodayの「返事待ち」でできる。 |
| Settings | macOS app menuの `Settings...`、`Command+,`、macOS Settings scene | 先頭のStatus OverviewでAI Provider、MCP、Sync、Privacyを確認でき、続くSettings Overview Pro Value rowでSync/MCPの有料価値とFree/local-only/fail-closed境界が分かる。ThemeはSettings内のAppearance tabに集約する。 |
| その他の行き先 | 「More」の `Inbox` / `Completed` / `Automation Activity`、`Projects` の中の個別project / Smart Lists | 既存store・executor・receipt経路のまま、入口だけを変える。 |
| Project Detail | `Projects` のproject card | 1Projectの実行管理としてOverview / Board / List、Task、Artifact、Timeline、Milestone、Local Suggestionsを扱う。 |
| Onboarding | fresh launchのfirst-run sheet | 最初のCaptureを `Open as Draft in Secretary` でSecretary会話の入力欄へ渡す（送信と承認はユーザー操作）か、サンプルProjectをTodayで試せる。完了ボタンもSecretary会話を開く。AIとCalendarは任意設定で、Skipも可能。 |

## Phase 14 access-flow map (2026-07-03)

Phase 14 product review maps each major user goal as `app launch -> entry point -> screen/state -> action -> result/approval`. This separates user-visible reachability, runtime/AX reachability, and manual-only release evidence.

| User goal | Access flow | Current reachability | Follow-up / PR |
| --- | --- | --- | --- |
| Project Board work | app launch -> Project Board -> `Projects` -> project card -> Overview / Board / List -> inspector/details | Reachable. Existing project operations remain unchanged. | Issue #616 |
| Inbox triage | app launch -> `More` -> `Inbox` -> capture or select item -> `Make Task` / `Make Project` / `Schedule Today` / `Review Later` -> optional Undo | Reachable. Runtime Inbox triage smoke covers mutation and undo path. | Existing runtime smoke |
| Today planning | app launch -> `Today` -> next-action card / bottom add field / Daily Planning Review -> Focus / Schedule Block / Reminder Draft | Reachable. Runtime Today completion smoke covers Today rail, local schedule draft, reminder draft, and visible completion. | Existing runtime smoke |
| Schedule Calendar apply | app launch -> `Schedule` -> `More` -> `Generate Draft` -> `Queue Calendar Apply` -> Assistant Queue approval | Reachable. Schedule remains a top-level planning surface and Calendar writes stay approval-gated. | Issue #616 |
| Completed recovery/follow-up | app launch -> `Completed` -> completed task row -> `Follow Up` / `Reopen` | Reachable from the More menu or `⌘6`; the row menu holds both actions. | Issue #616 |
| Settings Google Calendar destination | app launch -> `Settings...` / `Command+,` -> `Sync` -> Google Calendar save flow -> `Save Calendar` -> `Check Readiness` | Source identifiers existed, but runtime AX proof was unstable until the save-flow group and settings smoke were hardened. | #208 / PR #218 |
| Secretary planning or capture | app launch -> `Secretary` -> record or type -> `Save to Inbox` / `Generate Plan` -> Inbox or Pending Actions review | Reachable; the surface name is consolidated while the existing capture and review handoff remains. | Issue #616 |
| Onboarding first capture | first-run sheet -> type first capture -> `Open as Draft in Secretary` -> Secretary conversation composer (prefilled) -> `Send for review` | Reachable. Onboarding closes and the capture becomes the opening Secretary turn; nothing is saved or queued until the user sends it. `Open Secretary` on the finish step opens the same conversation. | #616 / PR #623 |
| Core Value Loop proof | clean source checkout -> Inbox capture/triage -> `Secretary` conversation -> type request -> `Send for review` -> Schedule `Queue Calendar Apply` (result stays on Schedule) -> `Pending Actions` approve -> Calendar write + execution receipt | Reachable and fail-closed. Runtime stages use only normal product routes and prove no write before approval; the approval stage uses an in-memory Calendar, so the proof makes no external writes. The manifest stores source commit plus redacted stage status only. | #617 / PR #624 |
| Launch readiness proof | developer/release -> `./script/build_and_run.sh --verify` -> Project Board visible-window proof | Required for release evidence, but default timeout could false-block cold SwiftUI launch. | #212 / PR #214 |

Historical Phase 14 evidence remains linked to the preserved workflow owners: #208 / PR #218, #209 / PR #217, #210 / PR #215, #211 / PR #216, and #212 / PR #214. Issue #616 changes their primary entry surfaces without changing the approval and mutation boundaries.

## Phase 14 hard-to-access or unproven paths

| Path | Access issue found | Verification layer | Status |
| --- | --- | --- | --- |
| Settings Google Calendar save/readiness | Runtime Settings save path could hang or miss `settings-google-calendar-id-save`; duplicate generic Save Settings identifiers made AX targeting brittle. | source + runtime + security | Fixed in #208 / PR #218; `./script/check_runtime_settings_save_smoke.sh` proves isolated UserDefaults persistence without token or path leakage. |
| Schedule apply after draft generation | `Queue Calendar Apply` was below the cockpit flow (#209 / PR #217), and the draft must remain local until the user reviews the proposed Calendar writes. | source + runtime schedule smoke + visual | Fixed in #209 / PR #217 and #615 / PR #622; queueing keeps the user on Schedule, shows the queued/applied/failed result with its reason and next step in every Schedule mode, and still routes Calendar writes through Pending Actions approval. |
| Done row recovery actions | `Follow Up` and `Reopen` were functionally present but visually detached from the completed task row on wide layouts. | source + visual | Fixed in #210 / PR #215; actions are attached to each completed row. |
| Secretary first-run path | Empty state must teach that users can record or type, then either save to Inbox or generate an approval-reviewed plan. | source + localization + visual + runtime AX | Issue #616 keeps the existing VoiceCaptureView flow under the Secretary surface; #617 / PR #624 adds `./script/check_runtime_secretary_conversation_review_smoke.sh` for typed `Send for review` with no write before approval. |
| Launch visible-window verifier | `build_and_run.sh --verify` could report a false blocker before the Project Board window appeared on a cold SwiftUI launch. | source + runtime verifier + security | Fixed in #212 / PR #214; default verify timeout now covers cold launch recovery. |

## クリック数

| 操作 | 導線 | クリック数 | 判定 | メモ |
| --- | --- | ---: | --- | --- |
| menu barからTodayを開く | menu bar icon -> `Open Today` | 2 | Pass | 通常起動でもTodayが最初に出る。最近のprojectも同じ手数で直接開ける。 |
| menu bar Quick Add | menu bar icon -> `Quick Add`入力 -> `Add` | 2 | Pass | menu bar Quick AddからInboxへ0画面遷移で実タスクを作れる。Project Boardを開かなくてもlocal DBへ保存し、Board/MenuBar summaryへ変更通知する。 |
| Project作成 | `Projects` -> `New Project`、または `⇧⌘N` | 1-2 | Pass | 速い。作成直後にtitle編集が明確である状態は維持したい。 |
| Project選択 | `Projects` -> project card | 2 | Pass | `⌘K` に名前を打っても開ける。最後に開いたprojectはウインドウが覚える。 |
| Project overview確認 | `Projects` -> project card -> `Overview` | 2-3 | Pass | 初期表示またはView segmentで、進捗、Task snapshot、実artifact、Timeline、Local suggestionを同一画面で確認できる。 |
| Project artifact確認 | Project overview -> `Artifacts` section | 1-2 | Pass | SQLite `artifacts` のproject/task linkを表示し、未連携時はno tracked artifactsとして扱う。 |
| Project artifact追加 | Project overview -> `Expected artifact path` -> `Track Artifact` | 2 | Pass | 絶対パスだけをexpected artifactとしてlocal SQLiteへ保存し、相対パスはworkspace未確定として保存しない。 |
| Project artifact削除 | Project overview -> Artifact row `Remove artifact link` | 1 | Pass | 実ファイルは削除せず、local SQLiteのartifact linkだけを削除する。存在しないlinkはmock successにしない。 |
| Inbox確認 | `More` -> `Inbox`、または `⌘4` | 1-2 | Pass | 未分類のものはTodayの「返事待ち」にも一件ずつ出るため、毎日開く必要はない。 |
| Inbox voice detail | `More` -> `Inbox` -> item row | 3 | Pass | Seeded voice memo metadata、transcript、interpretation summaryをInbox内で確認できる。 |
| Inbox / Todayのrow完了toggle | `Today`、または `More` -> `Inbox` -> rowのcheckbox button | 1-3 | Pass | Inspectorを開かず、local SQLiteのTask statusをDone/Plannedへ実mutationする。 |
| Inbox item分類 | Todayの「返事待ち」のcard、または `More` -> `Inbox` -> item選択 -> `Make Task` / `Make Project` / `Schedule Today` / `Review Later` | 1-4 | Pass | 分類action自体は1クリック。選択済みなら即実行され、store mutationを通る。 |
| Today確認 | 起動直後の画面、または `Today` | 0-1 | Pass | 今日以前の未完了task、期限内訳、local focus suggestion、time blockがproject横断で見える。 |
| Projects overview確認 | `Projects` | 1 | Pass | Project portfolio overviewで進捗、リスク、期限、次アクションを横断確認できる。 |
| Schedule確認 | `Schedule` | 1 | Pass | Unscheduled tasks、draft blocks、approval tokenをCalendar write前に確認できる。 |
| Completed確認 | `More` -> `Completed` | 2 | Pass | completed_at履歴、完了Project、最近の完了taskを確認できる。 |
| 選択中ProjectにTask作成 | headerの `Add Task` -> 入力 -> `Add` | 2 | Pass | 目標達成。columnの `+` と空columnの追加導線も2クリック。 |
| 別ProjectにTask作成 | `Projects` -> project card -> 下端の入力欄に入力 -> `Add` | 4 | Pass | 目的地変更があるため手数は増えるが、`Add Task` はOverview/HeaderからでもBoardへ切り替えてinline composerを即表示するため、押下後に入力欄を探す必要はない。Inbox capture用途はmenu bar Quick Addを使う。 |
| Taskを隣のstatusへ移動 | cardのchevron left/right | 1 | Pass | 目標達成。ドラッグしないユーザーにも分かりやすい。 |
| Taskを任意のstatusへ移動 | cardを対象columnへドラッグ | 1 drag | Pass | drag affordanceとdrop target表示がある。 |
| context menuでTask移動 | card右クリック -> `Move To` -> status | 3 | Watch | 補助導線としては有効だが主導線ではない。 |
| Task詳細編集 | cardの `Open task` 領域 -> inspector編集 -> `Save Changes` | 2 | Pass | カード選択はtap gestureだけに依存せず、キーボードフォーカス可能なButtonになっている。Edit / Fields / Suggestion / Save / Danger Zoneで分かれる。 |
| Task提案適用 | card選択 -> inspector `Apply Suggestion` | 2 | Pass | statusを進めるだけのlocal suggestionは外部LLMなしで実mutationを通る。 |
| Task削除 | card選択 -> `Delete Task` -> confirm | 3 | Pass | 破壊的操作なので確認があるのは妥当。 |
| Project詳細編集 | `Projects` -> project card -> inspector編集 -> `Save Project` | 3 | Pass | 右inspectorでtitle編集、status、task/artifact概要を一箇所で扱える。 |
| Project提案適用 | `Projects` -> project card -> inspector `Apply Suggestion` | 3 | Pass | 空Projectのfirst task作成、全Task完了Projectのcomplete、注目Taskを開く導線を外部LLMなしで実行する。 |
| Project完了 | Project inspector -> `Complete Project` | 2 | Pass | headerから削除し、選択中Projectの操作をinspectorに集約した。 |
| Project archive/delete | Project inspector -> action -> confirm | 3 | Pass | 破壊的操作なので確認があるのは妥当。 |
| Settingsを開く | macOS app menu `Settings...` または `Command+,` | 1 | Pass | Project BoardとMenuBarPanelの右上には置かず、作業画面内のTheme/Settings重複導線をなくす。 |
| Settings integrations確認 | Settings -> Status Overview | 1 | Pass | AI/STT/TTS/Calendar/Reminder/MCP/Sync/Privacy/Data Locationの状態をOverviewで確認できる。 |
| Theme変更 | Settings -> Appearance -> `Theme` segment | 2 | Pass | ThemeはSettingsのAppearance tabに集約済み。Project BoardにはTheme controlを置かない。 |
| AI Provider状態確認 | Settings -> Status OverviewまたはAI tabのProvider Readiness summaryを見る | 1 | Pass | 現在のproviderと認証/承認状態は先頭で分かり、AI tabでは全providerの設定状態をprovider切替なしで確認できる。 |
| AI Provider変更 | Settings -> provider picker -> provider | 2 | Pass | Provider選択時に自動保存されるため、保存ボタンを探す必要がない。AI Provider readiness rowで選択中providerの状態、smoke readiness、次の操作がすぐ分かる。 |
| Provider API key保存 | Settings -> API key field -> save key | 3 | Pass | 初期設定として3操作は残るが、readiness rowが「Keychainへ保存」「再入力」「manual smoke」の次操作を出すため迷子になりにくい。 |
| OpenCode Local設定 | Settings -> executable/workspace/model入力 -> approval toggle -> save | 5+ | Watch | 複数fieldが必要な設定だが、readiness rowが executable / workspace / approval の不足を先に示す。設定量自体はlocal subprocess providerの安全境界として許容する。 |
| 選択中MCP serverの接続確認 | Settings -> server rowの `Check` | 2 | Pass | 各server rowにEnabled/Disabled、接続結果、protocol versionを表示する。MCP/Sync tabはOverviewの `Show advanced settings` toggleをONにすると表示される。ON後の導線は従来通り。 |
| 別MCP serverの接続確認 | Settings -> 対象server rowの `Check` | 2 | Pass | Picker切替を不要にし、rowのCheckで対象serverを選択して接続確認できる。MCP/Sync tabはOverviewの `Show advanced settings` toggleをONにすると表示される。ON後の導線は従来通り。 |
| MCP実行境界確認 | Settings -> MCP tab | 1 | Pass | MCP paid execution boundary rowで、登録/接続確認はFreeでも可能、tools/callはProかつentitlement/policy/approval必須だと分かる。 |
| Sync状態確認 | Settings -> Status Overviewを見る | 1 | Pass | Planと状態がSettings先頭で分かる。Sync tabではpaid value rowがPro価値、Freeのlocal-only境界、backend未構成状態をtoggle前に示す。MCP/Sync tabはOverviewの `Show advanced settings` toggleをONにすると表示される。ON後の導線は従来通り。 |
| Pro価値確認 | Settings -> OverviewのPro Value rowを見る | 1 | Pass | Settings Overview Pro Value rowで、SyncとAdvanced MCP Executionの価値、Free/local-only、backend未構成、tools/call前のentitlement/policy/approval境界がタブ移動なしで分かる。 |
| Free userでSync開始 | Settings -> `External Sync` toggle | 2 | Pass | network前にupgrade gateで止まる。Free stays local / no data leaves this Mac の境界もtoggle前に見える。 |
| text commandからplan生成 | Secretary -> 入力 -> `Generate Plan` | 2 | Pass | 生成後にreview panelが同じ画面へ出る。 |
| 録音からplan生成 | Secretary -> `Record` -> `Stop` -> `Generate Plan` | 4 | Watch | 音声captureとしては自然だが、Inboxへの保存またはPending Actions reviewへ続く。 |
| Review実行 | `Approve` -> `Execute` | 2 | Pass | write actionは承認必須。approval不要なら1クリックで実行できる。 |

## ギャップ

| ギャップ | ユーザー影響 | 優先度 | 必要な修正 |
| --- | --- | --- | --- |
| Inbox分類後のsuccess/undo/next selectionを実装済み | Project化、Schedule化、後で確認の実mutation後に結果メッセージ、直前操作のUndo、次のInbox item自動選択を出す。 | Done | 連続triageの実機操作で、Undo後の復元先と選択状態を確認する。 |
| Today time blockはlocal plan止まり | Today viewはdue/overdue task、local focus suggestion、30分time blockを表示できるが、Calendarへの適用や自動再配置はまだしない。 | P2 | Calendar連携をrelease scopeに入れる場合だけ、適用前確認つきのschedule actionを追加する。 |
| Task card metadata stripはhosted runtimeで改善済み | Task card metadata strip は期限・優先度・繰り返しのうち意味のあるものだけを1行の意味的なTextへ統合する。状態は列が示すのでカードではくり返さず、VoiceOverには全ての値を読み上げる。 | Done | Hosted Light/Dark/Systemスクリーンショットで、選択カードを含めtitle、状態、優先度、期限、drag affordanceが欠落・重複しないことを確認する。 |
| Task card screenshot証跡は生成・目視確認済み | Task cardのtitle/status/priority/due/drag affordanceは実装済み。`docs/release/evidence/ui-screenshots/` のLight/Dark/System PNGで一時HOME、seed済みProject board、window captureの証跡を残した。 | Done | 以後のUI変更では `script/capture_ui_evidence.sh` を再実行し、生成PNGを目視確認する。 |
| Inspector summaryはsource-levelで改善済み | Task / Project inspector は編集できる項目そのものを先頭に並べ、同じ値をくり返す要約は置かない。Taskはtitle/status/priority/due、Projectはstatusと件数が最初に読める。 | Done | Light/Dark/Systemスクリーンショットでsummary、編集field、danger actionが狭いinspector幅でも重ならないことを確認済み。 |
| Settings詳細Formはtab分割済み | Settings詳細FormはOverview / Appearance / AI / MCP / Sync / Privacyのtabへ分割済み。Status OverviewはOverview、ThemeはAppearance、provider詳細はAI、MCP登録/権限/auditはMCP、同期はSync、通知/起動/WatcherはPrivacyに分けた。 | Done | `settings-appearance-light.png` / `settings-appearance-dark.png` とsource testでTheme pickerがSettings Appearanceに1箇所だけ存在し、Project Boardには重複Theme controlがないことを確認済み。 |
| Settings Overview Pro Value rowのスクリーンショット証跡は生成・目視確認済み | Settings OverviewはStatus Overview直下にPro Value rowを置き、Sync/MCPタブへ移動しなくても有料価値とFree/local-only/fail-closed境界を確認できる。`settings-overview-light.png` / `settings-overview-dark.png` でLight/Darkの表示崩れを確認する。 | Done | 以後のSettings Overview変更では `script/capture_ui_evidence.sh` を再実行し、Settings Overview PNGを目視確認する。 |
| Provider詳細設定は選択中providerだけを表示するcompact panelへ分離済み | Provider pickerの下に選択中providerに必要なfieldだけを出すため、他providerのAPI key、model、local executableは同時表示されない。AI Provider readiness summary（「ほかのプロバイダー」の折りたたみ）では残りのproviderのConfigured / Not configured / Local / Setup required / Approval requiredを短く見られる。 | Done | 未選択providerの状態確認にprovider切替は不要。 |
| MCP server別の接続状態証跡は生成・目視確認済み | 複数server rowのinline statusとrow単位Checkは実装済み。`settings-mcp-light.png` / `settings-mcp-dark.png` で複数server、Free MCP execution gate、row単位Check導線を確認済み。 | Done | 以後のSettings変更では `script/capture_ui_evidence.sh` を再実行し、Settings Appearance / MCP PNGを目視確認する。 |
| Phase 12 screenshot evidence | Inbox voice detail、Projects overview、Schedule cockpit、Done analytics、Settings integrationsを `inbox-voice-light.png`、`projects-overview-light.png`、`schedule-light.png`、`done-light.png`、`settings-integrations-light.png` と各Dark PNGで固定した。 | Done | Release evidence gateはこれらのPNGが欠けるとgreenにならない。 |
| accessibility検証が未完了 | Task card、column add、status move、destructive confirmationのlabel/helpはsource testで固定し、Task cardのOpen Detailsとstatus move controlsも別フォーカス対象に分離した。Toolbar -> board detail -> task card -> Inline Task Composer -> inspectorのsource-level VoiceOver focus anchors are fixed。Inline Task Composerはrelease VoiceOver証跡の必須focus pathにも含めた。Task / Project inspectorのfield、提案適用、保存、complete、restore、archive、deleteはaccessibility identifier / hintを持ち、キーボードだけで実行できる。Inbox / Todayのrow、Quick Add、分類action、Today summary、time blockにsource-level accessibility identifiers / hints / keyboard anchorsを追加済み。Project OverviewのTask snapshot、Local Suggestions、Artifactsはaccessibility identifier / label / hint付きのCRUD入口になっている。Light/Dark/System screenshot evidenceは生成・目視確認済み。実機VoiceOver focus order確認は残る。 | P1 | VoiceOverでProject board -> card -> Inline Task Composer -> inspectorの順序を確認し、崩れを修正する。 |

## 改善紐づけ

PR未作成のため、現時点ではcurrent branchの改善commitとsource testに紐づける。PR作成時はこの表をPR descriptionに転記する。

主な回帰テストは `Tests/SuisuiCoreTests/AppExperienceSourceTests.swift`、`Tests/SuisuiCoreTests/ProjectBoardStoreTests.swift`、`Tests/SuisuiCoreTests/ExternalMCPTests.swift`、`Tests/SuisuiCoreTests/SyncEntitlementTests.swift` に固定する。

| 導線 | クリック数上の改善 | 実装 | 回帰テスト |
| --- | --- | --- | --- |
| Project作成 / Project選択 / Project inspector | `Projects` からProjectを作成・選択し、右inspectorで編集、完了、archive、deleteを完結する。 | `Sources/SuisuiApp/Views/ProjectBoardView.swift`, `Sources/SuisuiCore/App/ProjectBoard.swift` | `AppExperienceSourceTests.testProjectBoardExposesPrimaryCRUDKeyboardShortcuts`, `ProjectBoardStoreTests.testDeleteProjectRemovesProjectAndTasksFromPersistentBoard` |
| Task作成 / Task編集 / Task削除 | 選択中Projectのheaderまたはcolumnから2クリックでTaskを追加し、card -> inspectorで編集・削除を完結する。 | `Sources/SuisuiApp/Views/ProjectBoardView.swift`, `Sources/SuisuiCore/App/ProjectBoard.swift` | `ProjectBoardStoreTests.testCreateTaskPersistsRequestedColumnMetadataAndDetail`, `ProjectBoardStoreTests.testUpdateTaskMovesCardAcrossColumnsAndUpdatesMetadata`, `ProjectBoardStoreTests.testDeleteTaskRemovesCardFromPersistentSnapshot` |
| Inline Task Composer accessibility | Inline Task Composerはtitle/detail/priority/due/create/cancelにaccessibility anchorsを持ち、Command+Returnで作成、Escapeでキャンセルできる。 | `Sources/SuisuiApp/Views/ProjectBoardView.swift` | `AppExperienceSourceTests.testInlineTaskComposerExposesKeyboardAndVoiceOverCreateAnchors` |
| Task status移動 | card上のchevronで1クリック移動、またはdrag/dropで任意statusへ移動する。 | `Sources/SuisuiApp/Views/ProjectBoardView.swift`, `Sources/SuisuiCore/App/ProjectBoard.swift` | `AppExperienceSourceTests.testKanbanTaskCardsExposeMouseDrivenStatusMoveControls`, `AppExperienceSourceTests.testKanbanCardsUseTaskComponentDragPreview`, `ProjectBoardStoreTests.testProjectBoardViewModelMovesDroppedTaskAndNotifiesOnce` |
| Task card metadata strip | titleとdrag affordanceを分離し、期限・優先度・繰り返しのうち意味のあるものだけを1行の意味的なTextにまとめ、狭いcolumnでも読み切れるようにする。 | `Sources/SuisuiApp/Views/ProjectBoardDetailViews.swift` | `AppExperienceSourceTests.testTaskCardsUseSampleInspiredNonOverlappingMetadataStrip`, `ProjectBoardMetadataLayoutSourceTests` |
| Project Add Task visibility | Overview/Headerの `Add Task` はBoardへ切り替えてBacklog composerを表示し、入力欄が見えない状態を作らない。 | `Sources/SuisuiApp/Views/ProjectBoardView.swift` | `AppExperienceSourceTests.testProjectAddTaskFromOverviewOpensVisibleBoardComposer` |
| Project artifact CRUD | Project OverviewのArtifacts panelからexpected artifactを2クリックで追加し、artifact rowから1クリックでlocal linkを削除する。どちらもlocal SQLite snapshotへ即反映し、実ファイルは削除しない。 | `Sources/SuisuiApp/Views/ProjectBoardView.swift`, `Sources/SuisuiCore/App/ProjectBoard.swift`, `Sources/SuisuiCore/Artifacts/ArtifactMonitoring.swift` | `ProjectBoardStoreTests.testCreateProjectArtifactPersistsExpectedArtifactInSnapshot`, `ProjectBoardStoreTests.testDeleteProjectArtifactRemovesLinkFromSnapshot`, `ProjectBoardStoreTests.testProjectBoardViewModelCreatesProjectArtifactAndNotifies`, `ProjectBoardStoreTests.testProjectBoardViewModelDeletesProjectArtifactAndNotifies` |
| Project Overview accessibility | Task snapshot、Local Suggestions、ArtifactsのCRUD入口にaccessibility identifier / label / hintを付け、Overviewからも支援技術でtask open、task create、suggestion open/unblock、artifact track/removeへ入れる。 | `Sources/SuisuiApp/Views/ProjectBoardView.swift` | `AppExperienceSourceTests.testProjectOverviewActionsAreAccessibleCrudEntryPoints` |
| Review Execute artifact作成 | Action Planのfilesystem artifact作成が `projectId` / `taskId` を持つ場合、作成ファイルと同時にlocal SQLite artifact linkを作り、Project OverviewのArtifactsへ戻す。 | `Sources/SuisuiCore/Tools/SystemTools.swift`, `Sources/SuisuiCore/Tools/SystemToolClients.swift`, `Sources/SuisuiApp/Composition/RuntimeToolCompositionFactory.swift` | `SystemToolTests.testFileSystemToolPersistsCreatedArtifactLinkWhenProjectIDIsProvided`, `AppExperienceSourceTests.testRuntimeAppCompositionDoesNotUseDemoOrInMemorySuccessPath` |
| Inbox capture / triage | MenuBar Quick Addまたは画面下端の共通入力欄から実タスクを作り、item選択後にMake Task、Make Project、Schedule Today、Review Laterを1クリックで実mutationへ送る。 | `Sources/SuisuiApp/Views/MenuBarPanel.swift`, `Sources/SuisuiApp/Views/ProjectWorkflowInboxView.swift`, `Sources/SuisuiApp/Views/ProjectBoardComposer.swift`, `Sources/SuisuiCore/App/ProjectBoard.swift` | `AppExperienceSourceTests.testMenuBarPanelProvidesFastInboxCaptureWithRuntimeBoardViewModel`, `ProjectBoardStoreTests.testProjectBoardViewModelQuickCapturesInboxTaskAndNotifies`, `ProjectBoardStoreTests.testProjectBoardViewModelQuickCapturePersistsToSQLiteInbox`, `ProjectBoardStoreTests.testProjectBoardViewModelInboxClassificationShowsFeedbackAdvancesSelectionAndUndo`, `ProjectBoardStoreTests.testSQLiteBoardStorePersistsInboxClassificationUndo` |
| Today planning | 起動直後の「今日」でdue/overdue、focus suggestion、time blockを確認する。 | `Sources/SuisuiApp/Views/ProjectWorkflowTodayView.swift`, `Sources/SuisuiCore/App/ProjectBoard.swift` | `AppExperienceSourceTests.testTodayWorkflowShowsRecommendationDueCountsAndTimeBlocks`, `ProjectBoardStoreTests.testProjectBoardViewModelBuildsDeterministicTodayPlanWithTimeBlocks` |
| Settings overview / Theme | macOS app menuまたは`Command+,`からSettingsを開き、Status OverviewはOverview tab、Theme segmentはAppearance tabへ集約する。Project BoardとMenuBarPanel右上にはTheme controlを置かない。Settingsは「More」の最後に一つだけ置く。 | `Sources/SuisuiApp/SuisuiApp.swift`, `Sources/SuisuiApp/Composition/SettingsRuntimeFactory.swift`, `Sources/SuisuiApp/Views/SettingsView.swift` | `AppExperienceSourceTests.testSettingsSurfaceStartsWithStatusOverviewForCoreOperationalAreas`, `AppExperienceSourceTests.testAppearanceSelectionIsConfiguredOnlyFromSettings`, `AppExperienceSourceTests.testProjectBoardSidebarAndToolbarDoNotHostThemeControls`, `AppExperienceSourceTests.testMenuBarPanelDoesNotHostSettingsOrThemeControls` |
| AI Provider readiness row | Provider picker直下に選択中providerの状態、smoke readiness、次の操作を表示し、API keyやlocal executionの不足を詳細field前に分かるようにする。 | `Sources/SuisuiApp/Views/SettingsView.swift` | `AppExperienceSourceTests.testAISettingsTabShowsSelectedProviderReadinessBeforeProviderFields` |
| AI Provider readiness summary | AI tab内の折りたたみ「ほかのプロバイダー」に残りのproviderの状態を短く表示し、provider切替なしでKeychain/API/local executionの不足を把握できるようにする。 | `Sources/SuisuiApp/Views/SettingsView.swift`, `Sources/SuisuiCore/App/AppSettings.swift` | `AppExperienceSourceTests.testAISettingsTabShowsSelectedProviderReadinessBeforeProviderFields`, `AppSettingsTests.testAppSettingsViewModelBuildsProviderReadinessRowsWithoutSecrets` |
| AI provider設定 | provider pickerの選択を自動保存し、選択中providerのfieldだけを表示する。 | `Sources/SuisuiApp/Views/SettingsView.swift`, `Sources/SuisuiCore/App/AppSettings.swift`, `Sources/SuisuiCore/App/LLMProviderCatalog.swift` | `AppExperienceSourceTests.testAISettingsTabShowsOnlySelectedProviderFields`, `AppSettingsTests.testAppSettingsViewModelPersistsProviderSelectionWhenSelected` |
| MCP接続確認 | Settings内のserver rowから対象serverを2クリックでCheckし、Picker切替を不要にする。 | `Sources/SuisuiApp/Views/SettingsView.swift`, `Sources/SuisuiCore/ExternalMCP/MCPRegistration.swift` | `AppExperienceSourceTests.testSettingsSurfaceShowsInlineMCPServerRowsWithCheckActions`, `ExternalMCPTests.testExternalMCPSettingsViewModelChecksSpecificRegistrationFromInlineRow` |
| MCP paid execution boundary row | 登録編集前にPro実行価値、Freeで可能な登録/接続確認、tools/call前のentitlement/approval/policy境界を表示し、課金状態が危険toolを自動許可しないことを示す。 | `Sources/SuisuiApp/Views/SettingsView.swift`, `Sources/SuisuiCore/ExternalMCP/MCPExecution.swift` | `AppExperienceSourceTests.testMCPSettingsTabSurfacesPaidExecutionBoundaryBeforeRegistrationEditing`, `ExternalMCPTests.testExternalMCPExecutionRequiresPaidEntitlementBeforeToolCall`, `ExternalMCPTests.testPaidEntitlementDoesNotBypassDangerousOrApprovalGuards` |
| Sync gate | Free userはExternal Sync開始前にdomain層で止め、Proでもbackend未構成ならtoggleをdisabledにしてmock successにしない。backend設定済みのnetwork failureは`Failed`とLast Attemptを残し、`Ready`へ戻して成功のように見せない。 | `Sources/SuisuiApp/Views/SettingsView.swift`, `Sources/SuisuiCore/App/SyncService.swift`, `Sources/SuisuiCore/App/Entitlements.swift` | `AppExperienceSourceTests.testSettingsSurfaceShowsSyncGateWithoutMockSuccessPath`, `SyncEntitlementTests.testSyncServiceFreeStartFailsBeforeNetworkClientIsReached`, `SyncEntitlementTests.testSyncServiceProWithoutBackendDoesNotReturnMockSuccess`, `SyncEntitlementTests.testSyncSettingsViewModelAllowsProToggleOnlyWhenBackendIsConfigured`, `SyncEntitlementTests.testSyncServiceConfiguredBackendRecordsNetworkFailureInsteadOfReturningReady`, `SyncEntitlementTests.testSyncSettingsViewModelShowsFailedStateAfterNetworkFailure` |
| Sync paid value row | Sync toggle前にPro価値、Freeのlocal-only境界、backend未構成時のno-upload状態を表示し、有料機能がdisabled toggleだけに見えないようにする。 | `Sources/SuisuiApp/Views/SettingsView.swift` | `AppExperienceSourceTests.testSyncSettingsTabSurfacesPaidValueAndLocalBoundaryBeforeToggle` |

## プロダクトレビュー

Problem: Suisuiは実働するboardとlocal dataを持ったが、まだ日々のPM cockpitとしてはProject detailの文脈整理が弱かった。

User pull: Project overviewでTask、Artifact、Timeline、Local suggestionが同じ画面にまとまり、Project inspectorで編集、削除、提案適用まで同じ右側の操作面に揃った。

Retention hook: Secretaryがcapture、Todayが次の一手、Pending Actionsが判断、Scheduleが予定、Projectsが案件単位の確認面を担う。次はkeyboard/focusとスクリーンショット検証を詰め、繰り返し操作の摩擦を減らす。

Monetization: Syncとadvanced MCPのgateは実装済み。Pro価値はSettings Overview Pro Value row、Sync paid value row、MCP paid execution boundary rowで、disabled toggleではなくstatus rowとして見える。

Risk: Artifact追加は絶対パスに限定してworkspace推測を避け、削除もDB linkだけに限定したため、local-firstの安全性は保てている。一方、相対パスやworkspace default連携はまだ未対応なので、次のUI作業はaccessibilityとvisual evidenceを優先する。

## 次の実装候補

1. P11-033: 実機VoiceOverでProject board -> card -> Inline Task Composer -> inspectorのfocus orderを確認する。
2. P11-040: Notion / Todoist / Linear / Motion の実操作メモを追加し、desk researchとの差分だけ更新する。
3. P5/P10: Developer ID signing / notarization / Sparkle appcast のrelease-machine gateを埋める。

## Keyboard (2026-07-07)

Project boardのkanban surfaceにフォーカスがあるとき(タスクカードをクリックすると自動でフォーカスされる)、次のショートカットが使える。テキスト入力中(inline task composer表示中、またはinspectorのfield編集中)はすべて無効になり、文字はそのまま入力欄へ渡る。

| Key | 操作 |
| --- | --- |
| `J` / `↓` | ボードの表示順(列の左→右、列内の上→下)で次のタスクを選択 |
| `K` / `↑` | 同じ表示順で前のタスクを選択 |
| `E` | 選択中タスクのtask inspectorを開く |
| `D` | 選択中タスクを完了にする(カードのstatus controlsと同じ`moveTask(.done)`経路。繰り返しタスクは次回occurrenceが作られる) |
| `1` / `2` / `3` | 選択中タスクの優先度をLow / Medium / Highに設定(既存の`updateSelectedTask`経路) |
| `⌘K` | コマンドパレット(destinations、projects、smart lists、Inboxへのタスク作成) |

順序ロジックは`ProjectBoardKeyboardNavigation`(SuisuiCore)にあり、`ProjectBoardKeyboardNavigationTests`で検証する。キーのUI配線自体はunit testでは検証できないため、ボードにフォーカスがある状態での手動確認を対象とする。

### Smart Lists

Workの`Smart Lists` sectionにpreset(`Due this week`、`High priority`、`Overdue`)と保存済みリストが並ぶ。`New Smart List…`でstatus/priority/due-within/overdue/検索テキストを組み合わせたフィルタを保存でき、選択するとboard detailに一致タスクのflat listが出る(Todayと同じrow componentを再利用)。選択は`selectedDestination`とは独立した`selectedSmartListID`で管理し、どちらか一方だけがアクティブになる。

## UX review fixes (2026-07-27)

Follow-up to a product-level UI/UX review. Findings are grouped by whether the
fix shipped in this pass.

### 修正済み

| 指摘 | 修正内容 | 実装 |
| --- | --- | --- |
| 承認面が `key: value` のJSONダンプだった | Plan引数を「ラベル: 値」の行として描画する。日付はロケール表示、内部IDは末尾へ降格。`riskLevel >= .write` は全項目を省略なしで表示する。全文は `accessibilityValue` にも載り、tooltipだけの経路ではなくなった。 | `Sources/SuisuiCore/Review/ReviewSession.swift`, `Sources/SuisuiApp/Views/ActionReviewPanel.swift`, `Sources/SuisuiApp/Views/VoiceCaptureView.swift` |
| 日付表示が面ごとに違い、生のISO文字列が露出していた | `SuisuiTimestampDisplay` に集約。`ProjectBoardTask.dueLabel` は表示用ラベルを返し、`dueAt` が保存値。Done の `2026-07-09T12:00:00Z` とScheduleの `"E d"` 固定パターンを廃止。 | `Sources/SuisuiCore/App/SuisuiTimestampDisplay.swift` ほか |
| 英語の複数形が壊れていた（`1 open tasks`） | `localizedCount(_:one:other:)` を追加し、主要サーフェスの可算名詞を単複2キーに分離。 | `Sources/SuisuiApp/LocalizedDisplay.swift` ほか |
| Todayに「次の一手」を指す面が4つあった | 内容が「他の候補はMoreにあります」だけの `TodayAISuggestionCard` を削除。焦点面はassistant railに一本化。 | `Sources/SuisuiApp/Views/ProjectWorkflowTodayView.swift` |
| Settings Overviewが状態名だけの折りたたみ2行だった | グループラベルに件数と対象名を表示し、`Needs Attention` は既定で展開。`needsAction` をグレーからattentionトーンへ。 | `Sources/SuisuiApp/Views/SettingsStatusOverviewView.swift` |
| 毎日使う行き先が二手先にあった | sidebarを一段にし、`⌘1`–`⌘7` を表示順（Secretary、Today、Inbox、Schedule、Pending Actions、Completed、All Projects）に割り当てた。 | `Sources/SuisuiApp/SuisuiApp.swift`（一覧はその後廃止） |
| 一段の一覧でも行き先が七つあり、返事が要るものが三つの画面に散っていた | 場所を `Today` / `Schedule` / `Projects` の三つにし、返事が要るものをTodayの「返事待ち」へ集めた。`⌘1`–`⌘3` が場所、`⌘4`–`⌘7` がInbox、Pending Actions、Completed、Automation Activity。 | `Sources/SuisuiCore/App/ProjectBoardPlaces.swift`, `Sources/SuisuiCore/App/TodayDecisionDeck.swift`, `Sources/SuisuiApp/Views/ProjectBoardToolbarContent.swift` |
| カードのタイトルが1行で切れ、説明文が3行取っていた | タイトルを3行 + `layoutPriority(1)`、説明を2行に。 | `Sources/SuisuiApp/Views/ProjectBoardDetailViews.swift` |
| Projects overviewが全カードに同じ判定ルール文を繰り返していた | ヘッダーの `info.circle` に1回だけ表示。 | `Sources/SuisuiApp/Views/ProjectBoardDetailViews.swift` |
| Assistant Queueが空でも `0 selected` と無効ボタンを表示していた | 行がない間はtriage/batchツールバーを出さない。 | `Sources/SuisuiApp/Views/ProjectWorkflowAssistantQueueView.swift` |
| 音声の信頼度を生の `%` で表示していた | 次の操作が変わる3段階（要確認 / ほぼ確実 / 明確に認識）へ。 | `Sources/SuisuiApp/Views/VoiceCaptureView.swift` |
| 通貨が `USD %.2f` 固定だった | `.formatted(.currency(code: "USD").locale(localizedDisplayLocale()))` へ変更し、アプリで選択した言語の通貨表示に揃えた。 | `Sources/SuisuiApp/Views/SettingsFeatureViews.swift` |
| Voice placeholderが存在しない場所「Assistant Queue」を案内していた | 「Review › Assistant Queue」と実際の導線名で表記。 | `Sources/SuisuiApp/Views/VoiceCaptureView.swift` |
| Localizable.strings に重複キーが78件あった | 値が同一の重複を削除（en 76件 / ja 59件）。 | `Sources/SuisuiApp/Resources/*.lproj/Localizable.strings` |

### 未修正（判断が必要）

| 指摘 | 未修正の理由 |
| --- | --- |
| Approve と Run が別ウィンドウ、かつAssistant QueueがReviewの2階層下 | 安全境界の設計判断。実行ゲートを音声ウィンドウへ広げるか、キューを横断パネルにするかはプロダクト側の合意が要る。 |
| ja catalog に値が食い違う重複キーが17件 | どちらの訳を採るかは翻訳判断。特に `"Suisui"` が `"すいすい"` に上書きされており（後勝ち）、製品名の表記方針を決める必要がある。対象キーは `Suisui` / `Welcome to Suisui` / `Add to Inbox` / `%d tasks` / `%d tokens` / `Reopen` / `Create task` / `Push branch` / `Create pull request` / `Review pull request` / `Merge pull request` ほか。 |
| Task card metadata chip が `maxWidth: .infinity` の塗りつぶしで入力欄に見える | `ProjectBoardMetadataLayoutSourceTests` が hosted visual runner での描画実績としてこの形を固定している。visual runnerを回せない環境では安全に変更できない。 |
| グローバルホットキーが ⌥Space 固定でリマップUIがない | ランチャーとの競合時に回避手段がないが、設定UI・永続化・競合検知を含む機能追加になるため別PR。 |
| 多カウント文字列（`%d tasks, %d open, %d done, …`）の複数形 | 主に分析系・AX文字列。2キー方式では組み合わせ爆発するため `.stringsdict` 導入時にまとめて対応する。 |

### 戦略レビューで除外

| 提案 | 除外理由 |
| --- | --- |
| Reviewを `Assistant Queue` 先頭、`Execution Record` へ改名する | 対応Issueと受け入れ基準がなく、選択時の初期画面も変わらないため導線改善にならない。#295が受け入れた `Automation Activity` と完了分析の分離を維持する。 |
| Doneのstreak・heatmap・best day/timeを削除する | #10と#295で受け入れ済みの生産性分析を失う。Task完了とOutcome達成を区別する#376の方針は、既存分析の削除ではなくOutcome ledgerで実現する。 |
| Taskへ `waiting_on` / `waiting_since` を直接追加する | #371の順序では#372/#373/#374/#376のWork Graphが先で、#411は待機理由・相手・次回確認日・Commitment・Outcomeを一体で扱う。Task単独の自由記述を先行すると同じ概念を二重実装するため、このPRでは追加しない。 |
| Onboardingを根拠IssueなしでPromise中心へ全面変更する | 現行のCapture → Today → Completeは到達可能な実装を説明している。Commitment/Outcome UIの受け入れ基準が成立してから、実在する導線に合わせて更新する。 |

### グローバルショートカットの競合からの回復 (2026-07-27)

`⌥Space` が他アプリ（Alfred / Raycast 等）に取られている場合、状態は `.conflict`
になるが `canRegister`（`.notRegistered` のみ true）も `canUnregister`
（`.registered` のみ true）も false になり、**Register / Disable の両ボタンが
無効のまま、死んだショートカットだけが残る**行き止まりだった。

- `canRegister` を「`.registered` 以外」に変更し、競合・利用不可からの再試行を
  可能にした（`SystemShortcutClient` 側は `hotKeyRef == nil` のため実際に
  `RegisterEventHotKey` を再実行する）。
- `isRetryingRegistration` / `recoveryHint` を追加し、ボタン文言を
  `Retry Global Shortcut` に切り替え、「競合アプリを終了するか割り当てを変更して
  から再試行。その間もアプリ内ショートカットは使える」と次の操作を示す。

任意キーへのリマップ（キーレコーダーUI + キーコード変換 + 永続化）は未実装。
