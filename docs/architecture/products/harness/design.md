# ExecLatch 設計書（Harness）

**2027-01-02・[IBM資料と工程評価](../process-evaluation.md)（P0・P1）**　現在の工程・主体・ツールと、許可された引数・出力先を実行直前に照合。会議リマインダーの検査は読取専用。業務側の禁止を上書きしない。 [ExecLatchの設計](https://github.com/albert-einshutoin/ExecLatch/blob/18694b3fa0464a9f7b8ee6c3abce5343c971d2ae/docs/design.md)

**2027-01-02・[成果物評価](../deliverable-evaluation.md)**　承認時と直前の出力先・版・作成／上書き・修復指定を最終引数に加えて照合する。引数だけでは識別できない変更があった。 [ExecLatchの記録](https://github.com/albert-einshutoin/ExecLatch/blob/d40da796ca68ea717a184d931a08434ea9ec012f/docs/design.md)

**2027-01-02・[判断の引継ぎ](../cookout-decisions.md)（P0）**　最終操作の検査では実行承認と現在の対象集合・可逆性を照合する。既読やレビューは許可にならず、実行報告だけなら照合を優先する。

**2027-01-01・[業務規則](../business-review.md)（P1）**　矛盾と未達条件は実行を止める。一致した返品も承認待ちとし、同じ操作の照会や受理済み拒否を保持。

**2027-01-01・[統合範囲](../model-free.md)**　ホストが固定した主体・宛先・引数と現在の権限を照合する。下見と予約済み操作を区別し、結果は実行権に変換しない。 [ExecLatchの正本](https://github.com/albert-einshutoin/ExecLatch/blob/main/docs/design.md)

**P0 承認と同一効果**　同一範囲・業務の原因、効果、対象、対象版を独立した検索結果と照合する。操作IDが変わっても承認を引き継がない。 [haroの比較とSuisuiの適用範囲](../haro.md)

[8製品の一覧と共通条件](../README.md) · [開発ロードマップ](roadmap.md) · [調査資料](../../references/harness.md)

**P0・P1 の工程連携**　`Preflight.prepare` で同じ操作の全配送と本人の承認記録を照合する。AIの判定や工程通過は承認の代わりに使わない。1件でも受理済みなら再送を拒否し、別の未解決配送が残ればSuisuiは後続も保留する。 [Noodle・TAKTの比較と採否](../noodle-takt.md#execlatch)

**実務追跡**　確定直後に応答が切れたら照合し、受理済みの同じ操作を拒否する。独立した実行枠の試験は検証用。 [実装と検証範囲](../field-trial.md#端末間の障害復旧)

**独立版との連携**　遅延確定、承認更新、重複防止期限、補償後の二重確定を模擬先で再生する。元の未照合操作を優先する。最終呼出しの時刻が欠けた場合は期限内と推定しない。 [公開データと競合比較](../field-comparison.md#execlatch) · [交換試験](../packaging-v1.md#independent-20261231)

**長期業務での判断**　ホストは予約・受理・観測を分ける。SuisuiのPRマージでは書き込み応答を失っても読取りで一度だけ照合し、結果不明なら承認済みの後続操作も止める。 [根拠と適用範囲](../continuity.md#execlatch)

## 担当と連携

**役割**　承認した相手・内容・条件が実行直前にも有効かを検査する。単純な版比較で防げない連携ミスを検出できるかが独立製品としての検証課題。

**実装済み**　[`harness/check/v1`](../../../../contracts/harness/v1/schema.json)。操作・指示・規則・事実の参照と承認期限、取消、履行状況、試行履歴から `allow / deny / reapprove / reconcile` を返す。別操作の承認は交換先へ渡す前に `denied` で拒否する。開始済み・結果不明なら照合、既に受理済みなら拒否する。`prior=not_started` で他の条件を満たす承認があっても、照合後の発行を証明できないため `stale` を返す。承認なしなら `reapprove` を返す。結果分類用の `classify` は将来案。

**受け渡し**　Yomikajiの提案からホストが宛先・本文・添付を固定し、承認を取得して再観測する。`allow` の後もホストが同じ版で試行枠を確保して実行する。未照合の追跡はNemuOki、事後評価はEvalFolio。本人確認だけで送信を許可しない。

**確認できる例**　[適合例](../../../../contracts/harness/v1/cases.json) の `edited`、`fulfilled`、`lost`、`absence-unproven-approval`、`absence-no-approval`、`recipient-changed`。

**実装時の判断（2026年12月30日）**　Swiftの承認・失効・照合の順序を維持。IDの同一性、期限との大小関係を保つ変換と判定の優先順をLeanで検査する。未照合の操作は取消より先に扱い、許可件数だけで適合を判定しない。 [今回の統合記録](../packaging-v1.md#research-integration) · [先行実験](../language-trials.md#harness)

**初回の言語・方式比較**　Swiftの判定順を維持する。Swift・Rust・Cの候補は各10,900件で一致したが、型付き入力で現行1,347 nsに対し1,342〜1,377 nsだった。取消を未照合より先に判定する誤実装では、誤許可がなくても照合要求を1,152件失った。 [比較と採否](../language-selection.md)

**設計判断と理由（2026年12月30日）**　ホスト接続までを標準の適合試験にする。副作用のある接続は最終引数・実行回数・直前の権限を模擬先で独立に確認する。判定器だけで接続全体の安全を主張しない。

**検証の範囲**　宛先が変わっても不透明なIDが同じなら検査を通ってしまう。最終引数と回数だけでは直前の権限撤回を検出できず、独立した権限記録を加えた模擬では不具合8件を検出し、正常9件の誤検出は0件。 [資料と判断の対応](../../references/harness.md) · [統合での採用条件](roadmap.md)

**本人に判断を戻す条件**　宛先を検証できない場合は実行を止める。再承認を要する業務上の重要変更が既存の規則だけでは決まらないときに、その例外だけを確認する。

[統合設計と8製品の分担](../README.md) に従う。単体の研究はExecLatch側、Suisuiの受入条件はこのリポジトリで管理する。

## 開発目標と研究案

以下は将来の拡張や比較実験を含む。現行の動作は冒頭の契約と適合例を参照する。

**ツールを組み込む開発者が、許可した操作だけを一度開始し、結果が不明なら安全に止められるようにする。** 埋め込みの判定ライブラリを先行させ、コネクタの適合性を調べるローカル試験器を検討する。独立利用例は経費申請アプリの承認後に口座や金額が変わったときの差し止めで、試験には架空の台帳を使う。

[Codex の権限設計](https://developers.openai.com/codex/agent-approvals-security/) から承認と実行環境の分離、[CaMeL](https://arxiv.org/abs/2503.18813) から信頼できない入力と制御の分離、[OpenHands](https://docs.openhands.dev/sdk/arch/overview) から判定とイベントの追跡を取り入れる。OS隔離は [Sandbox Runtime](https://github.com/anthropics/sandbox-runtime) などを比較する。隔離だけでは代理操作の宛先や承認内容は検証できない。

## 制御の流れと責務

| 境界 | 守る条件 |
| --- | --- |
| ホスト → 検査 | 登録済みの操作型・版、実装、データ区分、制限値、本人が見た内容、最新の業務事実を信頼できる経路で解決する。文書本文やモデルから承認情報を受け取らない。 |
| 検査 → ホスト | 判定は提案。ホストが承認の有効性、未使用枠、現在版、取消を短い取引で再確認して試行を確保する。同時要求の勝者だけが外部実行へ進む。 |
| ホスト → コネクタ | 開始を耐久記録してから、ロックを外して一度呼ぶ。実行キーと要求内容を試行に保存する。実行権限・資格情報はこの境界に限定。 |
| 観測 → 結果 | 受理IDと対象・要求内容が一致した場合に受理確定。タイムアウト、開始後の強制終了、内容不明のID衝突は結果不明。取消は既に始まった処理の失敗を意味しない。 |
| 復旧 | 結果不明を元のコネクタで照合する。未実行の確証と再承認が揃って初めて次の試行を許す。単体の検査とSuisuiの読み取りプレビューは再承認の時点を証明できず、`prior=not_started` への `allow` を `stale` で拒否する。別ストア間の記録が食い違う場合も照合を優先する。 |

## 将来の入出力案

ホストが操作と承認の参照を同じスコープで解決してから `check` に渡す。`operationRef` は論理操作、`commandRef` は宛先・本文・添付等の固定版、`factsRef` は再観測、`policyRef` は許可条件と上限。`approvalRef?` が欠け、承認が必要な操作は再承認へ戻す。

```json
{
  "input": {
    "operationRef":"op-9","commandRef":"draft/v3","approvalRef":"review-for-v2",
    "factsRef":"facts-21","policyRef":"policy-4","now":"2026-12-23T06:01:00Z"
  },
  "output":{"decision":"reapprove","reason":"content_changed","operationRef":"op-9"}
}
```

`decision` は `allow / deny / reapprove / reconcile`。まず範囲と型を検査し、既受理なら `deny/already_accepted`、未照合なら `reconcile`。資料受領や取消は `deny`、内容変更・期限切れは `reapprove`。入力偽装は `denied` エラー。検査依存先を読めない場合に許可を返さない。

`classify(attemptRef, observationRef) → status, reason, receiptRef?`。状態は `accepted / not_started / rejected / uncertain`。受理と確定拒否には根拠必須。開始前失敗はコネクタに渡っていない証拠が必要。受理と業務成果を別記録にする。検査と分類は読取専用で、単体CLIに実際のツール呼び出し機能を持たせない。

## 最初の性能実験

同じ操作定義から検査を毎回組み立てる方式と、型・版ごとに検査手順だけを事前構築する方式を比べる。キャッシュの対象から承認・権限・取消・残額・現在版を外し、規則改訂時に以前の手順を失効させる。[OpenHands](https://github.com/OpenHands/software-agent-sdk) とは共通の操作許可シナリオに限定して許可・拒否を比較する。OS隔離の強さや、外部結果を照合できるかは独立した評価欄を設ける。

## 性能の仮説と検証

- **誤許可と誤拒否**　対象・本文・添付・版・期限・権限・取消・予算を1条件ずつ変えた対と複合変異を合わせて1万件。仕様から人が固定した対照表と全件一致。全拒否する実装を正常対照で落とす。
- **競合と障害**　同じ枠へ32件同時要求。確保、開始、模擬受理、結果保存の前後で強制終了し、再計画と応答消失も入れる。重複受理・未承認呼出・不明からの再送・秘密値のログ出力は各0件。正常対照では必ず1件受理する。
- **判定費用**　1、32、256規則を逐次解釈する方式と、操作型別に事前整理する方式を同じ入力で比較。256規則でメモリ内判定のp95を2ms以内、同じ保存・承認を行う既存経路への追加時間をp95で5ms以内とする。保存時間と外部待ちは別掲する。

[Queueの承認](https://github.com/albert-einshutoin/Suisui/blob/1f0d6f8ce79211064861bae2649fecd482508f12/Sources/SuisuiCore/App/AssistantQueue.swift#L233-L270) は本人の意図を記録し、[ReviewSession](https://github.com/albert-einshutoin/Suisui/blob/1f0d6f8ce79211064861bae2649fecd482508f12/Sources/SuisuiCore/Review/ReviewSession.swift#L329-L355) が実行用の期限を扱う。後からトークンを発行しても、古い本人承認が更新されたことにはしない。[既存キー](https://github.com/albert-einshutoin/Suisui/blob/1f0d6f8ce79211064861bae2649fecd482508f12/Sources/SuisuiCore/Tools/Tooling.swift#L330-L342) はレビューセッションを含むため、再計画をまたぐ業務操作IDと併用する。
