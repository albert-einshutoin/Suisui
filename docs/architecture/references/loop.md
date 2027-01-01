# Loop｜中断しても同じ仕事を続ける

[資料一覧](README.md) · [Orchestrator](orchestrator.md) · [Harness](harness.md) · [Evaluation](evaluation.md)

## NemuOkiで採る着想と検証

Malcolm Featonbyの冪等性設計にならい、起床の重複と同じ業務操作の照合を分ける。[Temporal Cloudの制約](https://docs.temporal.io/evaluate/cloud/limits) を参照し、履歴の復元だけで副作用の完了を断定しない。

**統合判断**　ホストが締切から介入時間・着手の遅れ・見積り誤差を引く方式を条件付きで採る。起床不能な区間をまたぐ場合は、遅れる危険を明示する。固定の通知時刻や自動再送は採らない。 [設計と実測の範囲](../products/loop/design.md) · [次の比較と撤回条件](../products/loop/roadmap.md)

**資料のたどり方**　初回の8項目に独立リポジトリの資料ID（R01–R08）を付した。`NemuOki/docs/references.md` で、各IDから固定版・採否・限界・実験方法を確認できる。比較記録は E1–E4。以下の試験案には今回の比較で見送った方式も含む。

## 当初の比較課題

**最初の問い**　水曜15時にMacがスリープしていた。復帰後にタイマーと受信通知が重なっても、同じ催促を二度作らずに済むか。

最初に XState の復元仕様と AWS の冪等性の記事を読む。前者は「どの処理が再び動くか」、後者は「再び動いた処理が同じ依頼か」を扱う。両方を満たす最小のローカル実装を比較基準にする。

## OSSと実装の読みどころ

| 実装 | 見る箇所 | Suisuiで試すこと |
| --- | --- | --- |
| `R01` [XState](https://github.com/statelyai/xstate) · MIT | [Persistence](https://stately.ai/docs/xstate/v5/persistence) では、復元時に過去の action は再実行されず、invocation は再開時に起動し直す。 | 復元後の起動処理には観測だけを置く。書き込みを置いた場合の重複を模擬環境で検出する。 |
| `R02` [DBOS Python](https://github.com/dbos-inc/dbos-transact-py) · MIT | [Durable Workflows](https://docs.dbos.dev/python/tutorials/workflow-tutorial) の workflow ID、step 結果、復旧の粒度。 | 同じ起床イベントの重複排除と、別の起床から同じ操作への再到達を別々に試す。 |
| `R03` [Temporal TypeScript SDK](https://github.com/temporalio/sdk-typescript) · MIT | [Workflow の決定性](https://docs.temporal.io/workflow-definition)と[Activity の冪等性](https://docs.temporal.io/activity-definition)。 | 時計や外部観測を入力として固定する。SDKとサーバー一式の採用判断は保留する。 |
| `R04` [LangGraph](https://github.com/langchain-ai/langgraph) · MIT | [Persistence](https://docs.langchain.com/oss/python/langgraph/persistence) の thread と checkpoint。 | 判断器の内部状態を捨てても、ホストが承認待ちと次回時刻を復元できるか検査する。 |

## 論文

- `R05` [Durable Functions: Semantics for Stateful Serverless](https://www.microsoft.com/en-us/research/publication/durable-functions-semantics-for-stateful-serverless/)（2021） — 障害下で進捗を維持するプログラムの意味を整理している。正常時と復旧時の最終状態、外部から見える操作列を比較する手掛かりになる。
- `R06` [Serverless Workflows with Durable Functions and Netherite](https://arxiv.org/abs/2103.00033)（2021） — 復旧ログとスナップショットを組み合わせる方式。端末では、保存頻度を変えて書き込み量と復元時間を測る。分散処理のスループットは端末の予測値に使わない。

## 技術レポート・実装ガイド

- `R07` [AWS Builders’ Library — Making retries safe with idempotent APIs](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) — 「遅れて到着した要求」「同じIDで意図が違う要求」の節が重要。同じ依頼が別計画になっても操作IDを保ち、同じIDの引数が変われば照合で止める。
- `R08` [Temporal — Testing suite](https://docs.temporal.io/develop/go/best-practices/testing-suite) — 時間を進めて待機を試験する発想。水曜の期限直前、直後、木曜の会議開始後へ時計を飛ばし、実時間に依存しない試験を作る。

## Suisuiでの比較案

**既存の足場**（`1f0d6f8c`）　`Sources/SuisuiApp/Composition/DeadlineWatcherRuntime.swift:70–103` は30分間隔のタイマーを使う。`Sources/SuisuiCore/Tools/ExternalSideEffectJournal.swift:4–9,77–104` には開始前・開始済み・結果不明の区別と照合用の操作がある。タイマーだけで個々の仕事の再開は保証できない。

**単体の境界案**　`step(snapshot, event, now, remainingBudget) → transition, wakeAt?, requestedObservation?, stopReason?`。Loop は進行条件を計算する。ホストが業務の版を照合して遷移と次回時刻を保存し、外部操作を引き受ける。更新競合時は最新状態を読み直す。判断内容は Orchestrator に委ねる。

| 仮想時計と障害 | 期待する挙動 |
| --- | --- |
| 14:59に休止し、15:02に受領、15:10に復帰 | 期限超過を検知したら再観測する。受領が確認できれば催促を作らない。 |
| 模擬先が受理し、応答を失った直後に再起動 | 元の操作を結果不明として照合する。再計画しても二度目の送出はゼロ。 |
| 会議開始後に復帰し、前回の操作が未照合 | 新しい催促を終了する。元の操作の照合は残す。 |
| 同じ通知が連続し、修正回数も使い切った | 同一入力の再計算を止める。再起動で残り予算を増やさない。 |

単体では遷移の再現率・復元時間・保存量を記録する。統合では模擬先の受理件数とホストの未照合件数を突き合わせる。外部サービスの重複排除や照会手段がないときは、結果不明を維持する。
