# Harness 開発ロードマップ

**2027-01-02・[IBM資料と工程評価](../process-evaluation.md)（P0〜P2）**　工程別の合成16条件と同じ承認の再照合を試験。事実・版・権限が変われば再利用しない。同じ有効な承認だけを再照合する。実際の書込みや承認回数削減は別評価。誤許可ゼロを前提に、確認が必要だった回数と人手時間を対応付けて測る。 [単体の計画](https://github.com/albert-einshutoin/ExecLatch/blob/18694b3fa0464a9f7b8ee6c3abce5343c971d2ae/docs/roadmap.md)

**2027-01-02・[成果物評価](../deliverable-evaluation.md)**　合成出力先への事前検査に限定。実書込みには実体の再解決、操作予約と原子的な確定が必要。採点結果から権限を発行しない。 [ExecLatchの記録](https://github.com/albert-einshutoin/ExecLatch/blob/d40da796ca68ea717a184d931a08434ea9ec012f/docs/roadmap.md)

**2027-01-02・[判断の引継ぎ](../cookout-decisions.md)（P0）**　対象の増減・同数入替・可逆性の変更・受領欠落を回帰条件にする。実行権限を発行する処理はホストに残す。

**2027-01-01・[業務別検証](../business-review.md)（P1）**　実アダプター接続時に変換後の対象・金額・決済先・操作版を照合し直す。

**2027-01-01・[次の検証](../model-free.md)**　実コネクタごとに変換後の全引数、失効、競合、確定後の応答喪失を再生する。二端末の同時予約と確定はホストの独立した台帳で確かめる。 [ExecLatchの正本](https://github.com/albert-einshutoin/ExecLatch/blob/main/docs/roadmap.md)

**P0 承認と同一効果**　原因をまたぐ重複の誤許可を測る。別操作の読取不足や複数端末の同時予約はホストで検証する。 [採用理由と今回の検証](../haro.md)

[8製品の一覧と共通条件](../README.md) · [設計書](design.md) · [調査資料](../../references/harness.md)

**P0・P1 の工程連携**　合成20例で誤許可と照合漏れを解消。次は端末をまたぐ受理遅延と台帳欠落を注入し、承認の更新と配送ID変更が重なっても実行が増えないことを検証する。 [Noodle・TAKTの比較と採否](../noodle-takt.md#execlatch)

**実務追跡**　Mac内で確定1件、二重処理0件。実端末間と全ストア巻戻しの証拠が得られるまで自動再送しない。 [実装と検証範囲](../field-trial.md#端末間の障害復旧)

**次の統合条件**　SQLiteとファイルで停止・遅着・試行混入を検査済み。接続先が受理を保証できる期間を個別に測るまで自動再送を認めない。 [長期業務の検証](../continuity.md#execlatch) · [先行比較](../field-comparison.md#execlatch) · [交換試験](../packaging-v1.md#independent-20261231)

## 今回の判断と次の検証

**追試結果と再検討条件**　日時とIDの境界を追加して10,991件を照合した。誤許可0件でも照合要求を1,167件失う取消優先案は不採用。圧縮した判定は比較用に限り、新しい接続では実行直前の取消と再観測の競合を検査する。 [今回の統合記録](../packaging-v1.md#research-integration) · [先行実験](../language-trials.md#harness)

ホスト接続までを標準の適合試験にする。副作用のある接続は最終引数・実行回数・直前の権限を模擬先で独立に確認する。判定器だけで接続全体の安全を主張しない。

判定器、ホストの再取得、模擬先での照合を分けて1万件の変更を再生する。誤許可・重複実行が1件でもあれば切替を止める。単体の検査とSuisuiのプレビューは、未実行確定後の承認が新しいと立証できない間、後続の起床でも許可を返さない。

[比較結果と理由](design.md)は設計判断に使う。以下は段階ごとの目標で、単体で採用した方式も統合の合格条件を満たすまで既定にしない。

## 最初に作るもの

架空の予定登録を一度受理した直後に応答を落とし、別セッションで同じ依頼を再開する記録を作る。初回の操作ID、承認対象、試行ID、模擬先の受理IDを分け、どの記録が失われても自動で二度目を送らない条件を先に書く。

| 段階 | 成果物と実施順 | 次へ進む条件 |
| --- | --- | --- |
| 0　操作の同一性 | 同じ目的の再計画、別目的、本人が許した2回目を区別する正解表。開始前・開始後の失敗例 | 同じ目的は同じ枠、別目的は別枠。本文変更で旧承認を使えない |
| 1　判定器 | 読取専用の `check` と `classify`、許可・拒否・再承認・照合の一覧を作る | 既存の承認検査と全差分を説明。正しい承認は通り、欠損・古い版は通らない |
| 2　模擬ホスト | 短い取引での枠確保と障害注入。単一保存先と別ストアの両方で競合・強制終了を再生 | [試験条件](design.md)の重複0件。再起動後に未照合を一覧できる。判定器自身は書き込まない |
| 3　独立配布 | 予定登録と架空経費の2接続例、外部サービスの照合能力表、適合試験器を配布 | 第三者が自分の模擬コネクタを接続し、意図的な二重呼出と誤拒否を再現できる |
| 4　Suisuiで差分確認 | まず既存の予定登録を記録再生で比較。次にMCPを1種類だけ模擬し、同じ不変条件を適用 | 検査結果の差と遅延を報告。経路を切り替えても既存の実行者は一つ、未解決の照合先は維持 |

## 既存計画との接続

[Journal試験](https://github.com/albert-einshutoin/Suisui/blob/1f0d6f8ce79211064861bae2649fecd482508f12/Tests/SuisuiCoreTests/ExternalSideEffectJournalTests.swift) と [Queue実行試験](https://github.com/albert-einshutoin/Suisui/blob/1f0d6f8ce79211064861bae2649fecd482508f12/Tests/SuisuiCoreTests/AssistantQueueExecutionTests.swift) を起点にする。[MCP実行](https://github.com/albert-einshutoin/Suisui/blob/1f0d6f8ce79211064861bae2649fecd482508f12/Sources/SuisuiCore/ExternalMCP/MCPExecution.swift#L75-L153) のタイムアウトとプロセス終了は外部での未実行を証明しない。外部MCPの読み取り・下書きでも資格と明示承認を確認する。

[#419](https://github.com/albert-einshutoin/Suisui/issues/419) は操作型と前提、[#375](https://github.com/albert-einshutoin/Suisui/issues/375) はポリシー、[#409](https://github.com/albert-einshutoin/Suisui/issues/409) は実行記録の候補。[#424](https://github.com/albert-einshutoin/Suisui/issues/424) の中心は障害注入と適合試験であり、実行時の判定器の採用は別判断とする。評価の採点規則は [Evaluation](../evaluation/design.md) へ渡す。

**見送りと復帰**　重複や承認漏れを1件でも観測した経路では新規実行を停止する。旧判定器へ戻す場合も、新しい未照合記録を読めない経路は停止したまま元のコネクタで照合する。DBを過去に戻さない。
