# NemuOki 設計書（Loop）

**2027-01-02・[IBM資料と工程評価](../process-evaluation.md)（P0・P1）**　観測の残手数を再開後も引き継ぐ。終状態が同じでも途中で消費を巻き戻した履歴を拒否。停滞時も結果不明の操作を再送しない。 [NemuOkiの設計](https://github.com/albert-einshutoin/NemuOki/blob/6cf9e07826eb1903d219508414b4bbb4e102fd6a/docs/design.md)

**2027-01-02・[成果物評価](../deliverable-evaluation.md)**　進捗を示す根拠と操作の照合を分ける。周期だけを基準にすると7例中2例を誤停止候補にした。 [NemuOkiの記録](https://github.com/albert-einshutoin/NemuOki/blob/0e83e1af6b491e50a4117522ead30de9935aba74/docs/design.md)

**2027-01-02・[判断の引継ぎ](../cookout-decisions.md)（P0・P1）**　最後の有効な活動、通知履歴、期限と上限から再通知の要否を判定する。消費済みの起床を再利用せず、結果不明なら元の操作を照会する。

**2027-01-01・[業務規則](../business-review.md)（P1）**　担当・理由・期限を検査。期限前は待ち、到来後は再読、未照合なら期限より元の操作の照会を優先。

**2027-01-01・[統合範囲](../model-free.md)**　一時的に失敗した読み取り専用照会に限り、元の操作と残手数、試行上限、残時間から次の待ち時間を返す。 [NemuOkiの正本](https://github.com/albert-einshutoin/NemuOki/blob/main/docs/design.md)

**P0 再発と再観測**　範囲・確定原因・発生回の組で元の作業を引く。別通知を新しい作業と扱わず、解決後の再発は別に扱う。 [haroの比較とSuisuiの適用範囲](../haro.md)

[8製品の一覧と共通条件](../README.md) · [開発ロードマップ](roadmap.md) · [調査資料](../../references/loop.md)

**P0 の工程連携**　`assessReentry` で次の工程が周期へ戻る時だけ進捗を検査する。`assessDelivery` は配達IDと稼働中の記録を対応付ける。未観測の進捗は保留とし、セッションを見失ったことを再送許可に使わない。 [Noodle・TAKTの比較と採否](../noodle-takt.md#nemuoki)

**実務追跡**　応答が切れた操作は再送前に照合する。受理で操作参照を消去し、消費済みの手数を戻さない。 [実装と検証範囲](../field-trial.md#端末間の障害復旧)

**独立版との連携**　取消後の遅着と再起動を障害再生で確認する。起床処理を再開しても新規の送信権限は生じない。連続履歴の監査は消費台帳を置き換えない。 [公開データと競合比較](../field-comparison.md#nemuoki) · [交換試験](../packaging-v1.md#independent-20261231)

**長期業務での判断**　別の配達IDで同じ起床を受け取っても、ホストの発火IDと消費履歴を照合し、照会枠を二重に使わない。 [根拠と適用範囲](../continuity.md#nemuoki)

## 担当と連携

**役割**　確認待ちを含む中断作業を忘れず、再開・再観測・結果照合の時機を決める。業務別の最適化でも、結果不明のまま再実行しない条件は維持する。

**実装済み**　[`loop/step/v1`](../../../../contracts/loop/v1/schema.json)。保存状態・残り手数・イベント1件・現在時刻から次状態と `none / observe / reconcile` を返す。消費済みイベントを重複処理せず、取消後も未照合の操作参照を保持する。受理・取消による終了では起床予定を消す。消費済みでも結果イベントの操作参照の有無を検査する。自動起床や通知の配信は含まない。

**受け渡し**　ホストが時計・起床・排他・状態と消費済みIDと予算の一括保存、実際の照会・通知を担当する。再観測後の次の一手はYomikaji、実行前検査はExecLatch。送信試行の終了と資料の受領は別に追う。

**確認できる例**　[適合例](../../../../contracts/loop/v1/cases.json) の `resume`、`redelivery`、`timeout`、`accepted-with-wake`、`cancel-pending`、`duplicate-missing-result-ref`。

**実装時の判断（2026年12月30日）**　Swiftの遷移を継続し、履歴の検査に `ResumePolicy.verifyRecordedStep` を使う。直前の状態からの連続性、残り手数、操作参照、要求、失敗を1段ずつ照合する。ホストが状態を編集したら履歴を区切る。 [今回の統合記録](../packaging-v1.md#research-integration) · [先行実験](../language-trials.md#loop)

**初回の言語・方式比較**　Swiftの直接分岐を維持する。Swift・Rust・Cの4候補は履歴を含む各8,293件で一致した。JSON応答まで含めると現行25.75 µs、Rustの表駆動を組み込むと26.06 µsだった。表だけでは時刻、参照、消費量の検証を完結できない。 [比較と採否](../language-selection.md)

**設計判断と理由（2026年12月30日）**　ホストが締切から介入時間・着手の遅れ・見積り誤差を引く方式を条件付きで採る。起床不能な区間をまたぐ場合は、遅れる危険を明示する。固定の通知時刻や自動再送は採らない。

**検証の範囲**　前回の模擬27件では手遅れ0件。休止と見積り誤差を加えた108件で16件となり、5分の余裕を追加しても6件残った。起床保証や本人の反応時間は未実測。 [資料と判断の対応](../../references/loop.md) · [統合での採用条件](roadmap.md)

**本人に判断を戻す条件**　締切、重要度、本人が介入するために必要な時間を既存設定から読めず、通知の遅れが結果を変えるときだけ確認する。

[統合設計と8製品の分担](../README.md) に従う。単体の研究はNemuOki側、Suisuiの受入条件はこのリポジトリで管理する。

## 開発目標と研究案

以下は将来の拡張や比較実験を含む。現行の動作は冒頭の契約と適合例を参照する。

**ネットワークにつながらない端末でも、停止前の仕事を再開し、待機中は必要なときだけ起きる。** 埋め込み用の状態遷移ライブラリ、ローカル保存アダプター、履歴再生CLIを分ける。独立した最初の用途は、端末内のバックアップが遅れた場合に復帰後の次回確認を一つだけ予約する処理。常駐サーバーを必須にしない。

[XState](https://stately.ai/docs/xstate/v5/persistence) の復元時の再起動、[Temporal](https://docs.temporal.io/workflow-definition) の履歴から再現できる処理、[DBOS](https://docs.dbos.dev/python/tutorials/workflow-tutorial) の仕事ID、[Netherite](https://arxiv.org/abs/2103.00033) のログとスナップショットを比較する。ローカル版ではまず状態1行と対象イベントを保存し、長い履歴で復元費用が問題になったらスナップショットを増やす。

## 状態と保存

| 状態 | 入力と遷移 | 停止・復旧の規則 |
| --- | --- | --- |
| `waiting` | 期限、本人の回答、外部通知、復帰から `ready` へ | 古い通知で過去の判断を実行しない。取り逃した定期通知は一つにまとめ、現状を再観測する |
| `ready` | 鮮度不足なら観測、充足なら次の判断を要求 | 上限超過か、同じ情報で進展がなければ `paused` へ |
| `awaiting_result` | ホストから開始済み操作の結果を受け取る | 結果消失は `reconciling`。未確定のまま次の実行を要求しない |
| `reconciling` | 元の操作の照合結果から進行を再評価 | 照合不能なら本人の確認待ち。業務取消後も照合記録を残す |
| `paused / done` | 再開に必要な新事実が来た場合だけ `paused` を解除 | `done` の仕事を古いイベントで再開しない。別管理の照合は継続する |

**純粋な計算と保存を分ける。** `step` はイベント・時計・状態を読み、次の状態とホストへの要求を返す。保存側は `scopeRef, workId, eventId` で重複を除き、期待版と一致した場合に限り、イベント消費・次回起床・残り予算・未配達の要求を同じ取引に記録する。競合時は最新状態で再計算する。配達の再開には同じ要求IDを使う。業務上の操作枠はホストが別途照合する。

保存アダプターの案では単体利用先のホストはローカルSQLite、Suisuiは既存のDB所有者を通す。起床予定を時刻と仕事IDで索引化し、最短の期限にタイマーを一つ設定する。不在中の処理時刻は保証しない。暦の期限は絶対時刻と時間帯、起動中の処理時間は単調時計で測る。再起動で期限、累積消費、修正回数をリセットしない。

## 将来の入出力案

`step` の例。`snapshot` は状態と起床予定、`event` は重複排除用の識別子と発生種別。`now` は注入する時計。`remainingSteps` は判断可能な残り回数。発行済み要求の再配達で再度減らさない。

```json
{
  "input": {
    "snapshot":{"state":"waiting","wakeAt":"2026-12-23T06:00:00Z","remainingSteps":3},
    "event":{"id":"wake-12","kind":"resume"},"now":"2026-12-23T06:10:00Z"
  },
  "output": {
    "state":"ready","request":"observe","requestId":"wake-12/observe",
    "remainingSteps":2,"reason":"overdue_resume"
  }
}
```

`request` は `none / observe / decide / reconcile / ask_user`。`requestId` は要求があるときだけ返す本体内の配達ID。外枠の呼出IDとは別。`wakeAt?` は時刻待ちのみ、`operationRef?` は未照合時に必須。同一イベントIDで異なるデータは `invalid`。同一内容の重複は保存側が処理済みと返し、予算や版を増やさない。保存不能なら未確定の遷移を配達しない。

## 最初の性能実験

[DBOS](https://github.com/dbos-inc/dbos-transact-py) の永続ワークフローと、期限を一つ保存して再開する最小実装を比較する。保存先、確定時の耐久性、再送条件をそろえられたケースだけ時間を比較する。集中復帰では1件ずつ保存する方式と上限付きの一括確定を比較し、長く待つ仕事を追い越し続けないよう同一期限内を安定順に処理する。単なるメモリ内遷移は別に測る。

## 性能の仮説と検証

- **復旧**　小さな参照状態機械と同じイベント列を再生する。重複・順不同・取消・復帰・時計の巻き戻し・夏時間・書き込み中断を組み合わせた1万履歴で、業務状態と要求の集合が一致し、未解決操作の消失と重複受理が0件。
- **遅延**　1万・10万件の待機中に100件を同時に期限到来させる。全件走査と期限索引を同じ耐久設定で比較。起動中の10万件で期限から要求保存までのp95を100ms以内、再起動から最初の期限済み要求を保存するまでを1秒以内とする。
- **待機負荷**　新規入力も期限到来もない30分で、ポーリングによる全件検索とモデル呼び出しは0件。OSの起床回数、保存量、常駐RSSを報告する。

[既存の30分タイマー](https://github.com/albert-einshutoin/Suisui/blob/1f0d6f8ce79211064861bae2649fecd482508f12/Sources/SuisuiApp/Composition/DeadlineWatcherRuntime.swift#L70-L108) は日次確認に残す。[Journal](https://github.com/albert-einshutoin/Suisui/blob/1f0d6f8ce79211064861bae2649fecd482508f12/Sources/SuisuiCore/Tools/ExternalSideEffectJournal.swift#L77-L104) の結果不明を参照する。次の業務内容は [Orchestrator](../orchestrator/design.md)、開始可否は [Harness](../harness/design.md) が担当する。
