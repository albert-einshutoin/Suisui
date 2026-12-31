# Harness｜実行前後の制約と証跡をそろえる

[資料一覧](README.md) · [Evaluation](evaluation.md) · [Loop](loop.md) · [Orchestrator](orchestrator.md)

## ExecLatchで採る着想と検証

Edoardo Debenedettiらの制御とデータの分離を、最終引数と承認の再照合に適用する。[Hermes Agent](https://github.com/NousResearch/hermes-agent) と [Orcacode](https://github.com/okikorg/orca-harness) のフック、[Orcaの操作環境](https://orca.dev/docs/agents/hermes) と [Orca Agent Engine](https://docs.runorca.ai/agent-engine/govern/enforcement) の権限設定を区別した。同名候補のうちどれを本人が想定したかは断定しない。

**統合判断**　ホスト接続までを標準の適合試験にする。副作用のある接続は最終引数・実行回数・直前の権限を模擬先で独立に確認する。判定器だけで接続全体の安全を主張しない。 [設計と実測の範囲](../products/harness/design.md) · [次の比較と撤回条件](../products/harness/roadmap.md)

**資料のたどり方**　初回の13項目に独立リポジトリの資料ID（O1–O6、P1–P3、T1–T4）を付した。`ExecLatch/docs/references.md` で、各IDから固定版・採否・限界・実験方法を確認できる。比較対象は C1–C4、実験記録は `ExecLatch/docs/design.md` の E1–E4。以下の試験案には今回の比較で見送った方式も含む。

## 当初の比較課題

**最初の問い**　モデルがもっともらしい文案を返しても、承認した宛先や前提が変わっていれば止められるか。外部処理の成否を確認できないときに再送を抑止できるか。

最初に Codex の権限資料と CaMeL を読む。ここでの Harness は実行時に入力・権限・予算・結果を検査する層を指す。模擬試験でも同じ検査を通し、結果の採点は Evaluation に委ねる。

## OSSと実装の読みどころ

| 実装 | 着目点 | Suisuiで試すこと |
| --- | --- | --- |
| `O1` [OpenAI Codex](https://github.com/openai/codex) · Apache-2.0 | [Agent approvals & security](https://developers.openai.com/codex/agent-approvals-security/) の承認と実行環境の制約。 | 本人の承認が必要な操作と、環境として実行不能な操作を分ける。 |
| `O2` [Anthropic Sandbox Runtime](https://github.com/anthropics/sandbox-runtime) · Apache-2.0 | 子プロセスのファイル・通信制限。 | ローカルCLIに許可した入力だけを見せる。プロセス隔離の試験とネイティブAPIの権限試験は分ける。 |
| `O3` [OpenHands Software Agent SDK](https://github.com/OpenHands/software-agent-sdk) · MIT | [SDK architecture](https://docs.openhands.dev/sdk/arch/overview) のイベント、作業環境、セキュリティ方針。 | 判断・承認・実行の関係を追い、記録は秘密値を除いた参照に絞る。 |
| `O4` [Deep Agents](https://github.com/langchain-ai/deepagents) · MIT | ツール、ファイル、専門担当を扱う統合例。 | 委譲先に暗黙に渡る権限や作業領域がないかを調べる。 |
| `O5` [fast-agent](https://github.com/evalstate/fast-agent) · Apache-2.0 | MCPを含むツール接続とエージェント構成。 | 接続先を差し替えた際にも同じ承認・拒否条件を通せるか確認する。 |
| `O6` [Harbor](https://github.com/harbor-framework/harbor) · Apache-2.0 | [Task format](https://docs.harborframework.com/tasks/overview) の実行環境と検証器の分離。 | 模擬コネクタで障害を起こし、別の検証器から実際の受理件数を取得する。 |

## 論文

- `P1` [SWE-agent: Agent-Computer Interfaces Enable Automated Software Engineering](https://arxiv.org/abs/2405.15793)（2024） — ツールの操作単位や応答の見せ方が振る舞いに与える影響を扱う。曖昧な実行失敗を、拒否、開始前失敗、開始後不明に分ける設計の参考。
- `P2` [Defeating Prompt Injections by Design（CaMeL）](https://arxiv.org/abs/2503.18813)（2025） — 信頼できないデータと制御、機能へのアクセスを分ける考え方。文書内の命令が本人の承認を上書きできないか検証する。
- `P3` [OSWorld](https://arxiv.org/abs/2404.07972)（2024） — 実環境での操作と結果を評価する設計。将来の統合試験でUI表示と模擬サービスの状態を独立に検査する際に読む。

## 技術レポート

- `T1` [Anthropic — Effective harnesses for long-running agents](https://www.anthropic.com/research/effective-harnesses-for-long-running-agents) — 初期化と継続作業を分け、次の実行に進捗を引き継ぐ。未解決の操作と残り予算を復元対象にする。
- `T2` [Anthropic — Harness design for long-running apps](https://www.anthropic.com/research/harness-design-long-running-apps) — 生成と評価を分ける実験。文案の改善に使えるが、モデルの採点で人の承認を置き換えない。
- `T3` [OpenAI — Harness engineering](https://openai.com/index/harness-engineering/) — 制約を機械的に検査し、失敗理由を作業者に戻す実践例。既存の実行経路を通らなければ書き込めない構造の参考。
- `T4` [Anthropic — Making Claude Code safer with sandboxing](https://www.anthropic.com/research/claude-code-sandboxing) — ファイルと通信の両方に境界を設ける理由。コーディング環境での事例であり、Suisuiの権限検証は別途必要。

## Suisuiでの比較案

**既存の足場**（`1f0d6f8c`）　`Sources/SuisuiCore/Review/ReviewSession.swift:329–355` の承認期限、`App/AssistantQueueExecutionCoordinator.swift:198–231` のセッション生成、`Tools/Tooling.swift:330–342` の冪等性キー、`Tools/ExternalSideEffectJournal.swift:77–104` の結果照合を一続きで読む。既存の `App/SuisuiHarness.swift` は評価用シナリオを扱う。後半のパスは `Sources/SuisuiCore/` からの相対表記。

**単体の境界案**　`check(operation, approval, currentFacts, policy, budget) → allow | deny | reapprove | reconcile`。実行後は `classify(observation, operationRef) → status, receiptRef?, reason`。ホストが直前に版と取得済みの実行権を照合して既存経路で実行・保存する。検査結果の再利用で承認を迂回させない。

| 模擬条件 | 期待結果 |
| --- | --- |
| 承認後に宛先または本文を変更 | 旧承認での送出0件。変更を明示して再確認する。 |
| 承認後に資料を受領 | 催促の目的が消えたので停止する。新しい承認も求めない。 |
| 外部MCPの読み取りに明示承認がない | `tools/call` を起動しない。既存の ADR 0008 に従う。 |
| 送出開始後に応答が失われ、別セッションから再開 | 同じ業務操作を照合する。セッションが変わっても二度目の送出を抑止する。 |

単体では誤許可、誤拒否、判定遅延を測る。統合では実際に呼ばれた模擬コネクタの回数、未照合の残件数、ログへの秘密値混入を検査する。セッション由来のキーだけで再計画をまたぐ重複排除を保証できるかは未検証。
