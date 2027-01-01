# 独自学習を行わない8製品の開発とSuisuiへの統合

このページは会議用の取込時点の記録。後続の[業務規則と取込版](business-review.md)では、金額・数量を含む業務判定を読取専用コマンドからも利用できる。

2027年1月1日 · [分担と責任](README.md) · [固定手順](packaging-v1.md) · [実務追跡](field-trial.md)

## 判断

モデルを学習せず、同じ観測を与えると同じ判定を返す公開v1を維持した。外部送信、承認、予約の確定、永続化、時計と起床はホストが持つ。単体研究の対象と組み込む処理を分け、Suisuiは[固定値](../../../contracts/products.lock.json)に一致する5ファイルずつを検査する。新しいライブラリ機能や比較CLIをv1の応答から暗黙に呼び出さない。

| 製品の判断記録 | 確認対象 | 単体の比較と限界 |
| --- | --- | --- |
| [Yomikaji](https://github.com/albert-einshutoin/Yomikaji/blob/fba52843bce3b428aa09fdd8d4854be6633c23f0/docs/roadmap.md) | [fba52843](https://github.com/albert-einshutoin/Yomikaji/tree/fba52843bce3b428aa09fdd8d4854be6633c23f0) | 合成256件で期限内の計画成立または完了済みは固定直列154件、期限を考慮した直列165件、並行計画172件。手順を実際に完結した割合は未測定。 |
| [ExecLatch](https://github.com/albert-einshutoin/ExecLatch/blob/1df8b6db4ed746587f534e3f6beeb4359dde387b/docs/roadmap.md) | [1df8b6db](https://github.com/albert-einshutoin/ExecLatch/tree/1df8b6db4ed746587f534e3f6beeb4359dde387b) | 合成10,240条件で不適切な許可候補15件を止め、未照合6,144件を維持。順序の異なる720通りで不正な719通りを検出。実端末間の排他は未確認。 |
| [NemuOki](https://github.com/albert-einshutoin/NemuOki/blob/2cce86388fa43d44f03cebb6600948eae2e0ca81/docs/roadmap.md) | [2cce8638](https://github.com/albert-einshutoin/NemuOki/tree/2cce86388fa43d44f03cebb6600948eae2e0ca81) | 正常と中断の1万組で状態遷移が一致。未確定2,500件を保持。照会失敗への待ち時間分散を採用。端末全体の巻戻しには別の確定記録が必要。 |
| [SenseLint](https://github.com/albert-einshutoin/SenseLint/blob/2460e9c34183d858587513ba8224d79a4f8c5dea/docs/roadmap.md) | [2460e9c3](https://github.com/albert-einshutoin/SenseLint/tree/2460e9c34183d858587513ba8224d79a4f8c5dea) | 合成89例で誤確定・過剰保留は各0件。同じ出典と時間の条件を持つpySHACLも同じ結果。規則の違う比較を速度や精度の優位と解釈しない。 |
| [TokiGraph](https://github.com/albert-einshutoin/TokiGraph/blob/8a4f2741472148c1a76e8ff5cb3f45e163a370d3/docs/roadmap.md) | [8a4f2741](https://github.com/albert-einshutoin/TokiGraph/tree/8a4f2741472148c1a76e8ff5cb3f45e163a370d3) | 合成1,024辺の差分取得でp95が5.83 msから3.11 ms。100万辺の集中条件では先頭20件で打切り。永続索引と並列化を既定にはしない。 |
| [Mochiwaza](https://github.com/albert-einshutoin/Mochiwaza/blob/f029423f998526806b7c9ca5f2cfacae86d81efb/docs/roadmap.md) | [f029423f](https://github.com/albert-einshutoin/Mochiwaza/tree/f029423f998526806b7c9ca5f2cfacae86d81efb) | 合成160表の金額・数量320項目で期待値との一致は先頭行方式240件、全行照合320件。公開見出しからの候補は確定扱いしない。 |
| [EriMichi](https://github.com/albert-einshutoin/EriMichi/blob/793c05bd5aaf9a2dd55f78433445d91cd38eb4ac/docs/roadmap.md) | [793c05bd](https://github.com/albert-einshutoin/EriMichi/tree/793c05bd5aaf9a2dd55f78433445d91cd38eb4ac) | 固定履歴30課題で現行順は11件、速度優先は7件成功。説明込み局所経路は10区間ともp95が5 ms以内。通常JSON交換の最大エスケープ4区間は未達。 |
| [EvalFolio](https://github.com/albert-einshutoin/EvalFolio/blob/a5e704c6e5f41280c0c518d938ed6fbdde16b939/docs/roadmap.md) | [a5e704c6](https://github.com/albert-einshutoin/EvalFolio/tree/a5e704c6e5f41280c0c518d938ed6fbdde16b939) | 合成16課題×3反復で対応比較の中央値4.66 ms。既存集計4.17 msに対して検査が増えるため比較を明示したときだけ利用。 |

各行は独立版の記録で、対象データと分母は製品ごとに異なる。全体の自律完結率や製品間の性能順位には換算しない。

## 読取工程での使い方

- [読取工程](../../../Sources/SuisuiCore/App/MeetingReview+Workflow.swift)で任意の再利用記録を受けた場合、元の有効時刻、観測時刻、経路と現在許可された履歴を照合する。権限の世代を再確認し、原出典の撤回、別経路、推測や未確認の資料では従属工程に進まない。合格後も現在の閲覧権・選択・本文の再検査を省略しない。
- [結果照会](../../../Sources/SuisuiCore/App/MeetingReview.swift)の一時的な失敗をホストが記録したときだけ、同じ依頼・業務・版・操作の再照会に待ち時間を返す。照会枠を二重に消費しない。試行・時間上限では未解決の参照を残す。実送信やタイマー登録を行わない。
- 変換後の操作を検査するときは、同じ対象の履歴と独立した試行・受理記録が必要。承認済みの主体・宛先・引数・期限と予約を照合する。下見や予約一致だけでは次の読取を解放しない。実引数は外部交換、監査結果、ログに出さない。
- [交換試験](../../../script/products/Proof.swift)では固定手順の依存関係と所要時間、適格候補の差、照会の予算を追加照合する。交換するのは公開v1の呼出先で、組込専用の追加判定は共通。Mochiwazaの技能カタログとEvalFolioの対応比較は各単体製品で管理する。会議資料以外の技能を既定のUIに追加していない。

## FrontierRSIをどう使うか

[公開ベンチマーク](https://frontier-rsi.org/)と[評価設計](https://www.abundant.ai/research/frontier-rsi)から、同じ条件での反復、正しさ・資源制約の先行検査、比較前に基準を固定する考え方を採用する。[公開課題](https://github.com/abundant-ai/frontier-rsi)には評価用データも含まれる。読んだ例は回帰用に限定し、未知の課題での改善を主張しない。ここでは設計を比較した。GPU課題やモデル学習は実行していない。

1. 比較前にEvalFolioで対象、派生元、除外理由、採点器、2案の版と予算を固定する。評価対象がテスト、上限、受理台帳を変更した試行は採用しない。既知の失敗を修正したら別の資料群で再検証する。
2. YomikajiとNemuOkiでは、制限時間までの提出、必要な再照会、失った操作を別々に記録する。ExecLatchで最終引数と独立した受理結果を分け、未承認や二重確定は速度で相殺しない。
3. SenseLint・TokiGraph・Mochiwazaでは、同じ原出典の派生物を学習・開発・評価の異なる集合に入れない。根拠を失った正答や全件保留を改善として扱わない。EriMichiでは同じ候補と負荷で品質、待ち時間込みp95、処理率、完了単価を併記する。
4. 全製品を首位との差だけで採点する方式は見送る。安全上の違反、費用欠測、低い処理率が集計で隠れるため。今回の単発比較から反復的な自己改善の効果は判断できない。

## 検証手順と次の判定

[独立ビルドと交換](packaging-v1.md)の手順で固定ファイルを比較し、ビルド前後に8製品のHEAD、origin/main、作業状態を照合する。各単体版のテストとホストの適合試験は別集計。Suisuiの実行環境は[完全検証と選択実行](../../quality/selective-ci.md)に従う。

30日追跡の翌日分では、開始時に固定したIssue 247件とPR 2件はいずれも未完了。実請求・修正時間は全件で欠測。更新中の正本と変更前のmainを比較した当日監査は不一致として保存し、統合候補の検査とは区別した。実端末間の障害復旧、請求と個別案件の対応、未知資料での長期品質は継続観測する。既存モデルの利用は許諾されたデータと実行条件を用意できる場面で検討する。

### 2027-01-01 の統合候補での確認

- [統合コード](https://github.com/albert-einshutoin/Suisui/commit/4e0ef811)を対象に、製品の独立ビルド、v1の適合例154件、通信形式の検査88件に合格。8通りの個別交換と全製品同時交換で結果が一致した。逐次・並行の読取、資料差替え、中断後の復旧、予算不足、照会失敗の待機、最終確認後の再発も検査した。
- [計測コード](../../../script/products/Proof.swift)で同じ会議資料の期待値を毎回照合。初回を別計測し、製品ごとの組込・常駐CLIと組込統合を各1万回ずつ5回実行した。組込統合の各回のp95は88.208〜127.958 µs、中央値は95.166 µs。単一Macの合成入力による局所計測で、ファイルの読込、モデル推論、実通信を含む業務時間や競合比は示さない。
- 統合対象のSwiftテスト85件、製品検証用ツール18件、CI制御85件に合格。SwiftPMのテスト列挙が返すモジュール名とビルドされたテスト製品名の違いを解消した。単一バンドルと分割バンドルを実ファイルで判別し、欠落・混在・件数不一致を失敗とする。
