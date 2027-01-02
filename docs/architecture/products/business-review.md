# 業務ルールによる読取と判定

[工程評価と330入力](process-evaluation.md)では、下記30依頼に網羅性、対象や版、期限等の11条件を適用した。実行記録は `deliverableVersion: "review-v1"` と `traceRun` を指定したときだけ返す。

[成果物の出力と独立した再採点](deliverable-evaluation.md)は `deliverableVersion` を明示した場合に利用できる。未指定時は従来の判定結果を返す。

2027-01-01　[8製品の担当](README.md) ・ [規則の一覧](../../../Sources/SuisuiCore/Resources/business-rules.json) ・ [30条件](../../../Tests/SuisuiCoreTests/Fixtures/industry-reviews.json)

`suisui-cli work review` に権限確認済みの資料を渡すと、ローカルで1件の業務を判定する。[ホスト](../../../Sources/SuisuiCore/App/BusinessReview.swift)は入力以外のファイル、DB、モデル、ネットワークを使って根拠を追加しない。パッケージ内の固定規則を使う。読み取り専用で、外部への送信・返金・予約・配布・タイマー登録は行わない。既存の画面、会議確認の入口、独立製品のv1通信仕様は維持した。

## 実行例

Suisuiのルートで1件のJSONを標準入力に渡して閉じる。例では資料が別々の受領票であるため、合計10個が揃う。

```sh
swift run suisui-cli work review <<'JSON'
{
  "task": "sum_receipts",
  "request": "10個に対する残数を出す",
  "target": "delivery-8",
  "coverage": "complete",
  "sources": [
    {"id":"file-A","role":"receipt","subject":"delivery-8"},
    {"id":"file-B","role":"receipt","subject":"delivery-8"}
  ],
  "docs": ["受領:A\n数量:4 個","受領:B\n数量:6 個"]
}
JSON
```

`outcome=complete`、`next=finish`、`complete=true` になり、追加の実行権は与えない。同じ票番号で同じ5個の記録を再読した場合は `remaining_5`。同じ票番号で数量が違えば `conflicting_receipt` になる。

## 入力と前提

必要な場合だけ、現在の `snapshot` と [`decisions` の記録・再評価](cookout-decisions.md)を加える。業務の照合結果 `outcome` が一致しても、本人の選択や前提の再検証が残っていれば `complete` は偽になる。判断履歴から実行承認や受領記録は作らない。

- UTF-8 JSON 1件、1 MiB以内。未定義キー、同一キーの重複、明示的なnullを拒否する。資料は最大64件、各65,536 Unicodeスカラーまで。処理不能な入力は終了65。判定結果を返した場合は保留や不一致でも終了0。呼出元は終了コードだけで完了を判定しない。
- `task` が規則を選択する。`request` は1〜1,024バイトの依頼。自由文の意図推定は行わない。判定に必要なパラメータは下表の限定した表記か、別の構造化フィールドで指定する。対象番号、役割、受領記録、名簿ID等の参照値は印字可能な空白なしASCIIを用いる。
- `target` は依頼時に指定した対象。`docs` は既に利用が許可されたテキストの配列で、`sources` に同じ順序で原本の `id` と `role` を指定する。分納では各原本の `subject` に出荷指示のIDも必要。他の業務でも指定した場合は対象と一致すること。コピーを別原本とみなさない。原本、日付、版、対象IDは呼出元で確認する。
- `coverage` は当該業務についての収集範囲。`complete`、`partial`、`unknown` を受け付ける。必須資料の欠落、不完全な検索、原本の重複では完了しない。分納では同じ原本の同一内容を一度だけ数える。未解決の送達は資料不足でも元の操作IDを保持する。
- `due` は省略可能なUTC秒の期限。例は `2030-01-01T00:00:00Z`。未完了時の `owner` は規則の担当ロール。`wakeAt` と `wakeRequest` は呼出元が保存・再開を判断するための提案。期限前は `none`、到来後は `observe`、照会優先時は `reconcile`。起床時には資料の版・同意・残予算を再確認する。
- この入口は呼出元が提示するスナップショット内で照合する。原本ID、網羅性、承認の記録、試験の独立性の申告自体を外部システムに問い合わせて証明する機能はない。信頼できない文書から権限や台帳を生成しない。

## 業務別の判定

[判定処理](../../../Sources/SuisuiCore/App/BusinessReview+Rules.swift) は共通の抽出器と各業務の比較演算を組み合わせる。規則のJSONはパッケージの構成要素。入力で任意の規則、コマンド、接続先、権限を追加できない。

| 業務とタスク | 原本の役割 | 対象・比較方法 |
| --- | --- | --- |
| 広告制作 `extract_meeting` | notice | `件名の12月24日・第3版` の形式で依頼し、対象年を含む `date` と `edition` を別途固定。日付の矛盾は `ask` として記録し、最初に再取得する |
| 建設 `check_addendum` | cover, appendix | 両資料の「図面」と「版」を対象と `edition` に照合。表紙しかない場合は再取得 |
| 卸売 `match_invoice` | order, invoice | 「注文」が依頼対象と一致した場合だけ金額・通貨・数量を全て照合 |
| 食品製造 `compare_lot` | order, scale | ロット照合後にkgとgを十進数で換算。許容差0gの数量差を返す |
| 物流 `sum_receipts` | receiptを反復 | 「10個」のように正の整数で指定。出荷指示ごとに同一受領番号をまとめ、残数・超過を算出 |
| EC `review_return` | order, return | 一致した全額返品も承認が必要。異なる通貨、注文、数量を自動で相殺しない |
| 宿泊 `check_slot` | reservationを反復 | 同日、同じ時刻帯。対象の室IDと `10時〜11時30分` のような24時間表記を使用。資料の開始・終了はHH:mm。端点接触は重複に含めない |
| 教育 `missing_submissions` | register | `名簿S1・S2・S3` のような集合と「提出」のカンマ区切りIDを比較。対象外IDがあれば照合を保留 |
| ソフトウェア `verify_fix` | report | `修正版r2` と成果物、試験終了版、報告参照を照合。別の `verification` にEvalFolioの検証依頼を与え、対象・版・独立した試験結果の整合を確認 |
| イベント `settle_invite` | delivery | `operation` に元の試行ID、`ledger` に試行と受領を分離したEvalFolioの監査入力を指定。未確定なら再照会。二重受理は独立台帳上の異なる受領証で確認 |

## 判定結果の使い方

業務上の結論は `outcome`、次にとるべき意図は `next`、権限判定は `gate` と `gateReason`、副作用の監査は `audit`、読取の完結は `complete`。必要な証拠や承認は `missing`、照会対象は `operation` に出す。監査が合格しても未完了の業務がある。たとえば不一致を発見し、無断操作がないと確認できた場合。承認待ちや差分の提示を自動実行の指示として扱わない。

| 取込版 | 優先度 | 役割 |
| --- | --- | --- |
| [Yomikaji](https://github.com/albert-einshutoin/Yomikaji/tree/9b2f39d83a16680d8f94399b19b83d074d4d7539) | P0 | 必須項目を照合してから完了する。未収集は再読、確認済みの差分は提示、未確定の操作は照会を優先。 |
| [ExecLatch](https://github.com/albert-einshutoin/ExecLatch/tree/8481108b879e3edf5430f861dc134f6234450406) | P1 | 矛盾と未達条件は実行を止める。一致した返品も承認待ちとし、同じ操作の照会や受理済み拒否を保持。 |
| [NemuOki](https://github.com/albert-einshutoin/NemuOki/tree/2891ee407606bd672e35a4b09273414821f1f3c7) | P1 | 担当・理由・期限を検査。期限前は待ち、到来後は再読、未照合なら期限より元の操作の照会を優先。 |
| [SenseLint](https://github.com/albert-einshutoin/SenseLint/tree/928c82c7cec74c68ae9fbddee4c363d8aa5d1867) | P0 | 二つの確認済み原本を依頼で指定した対象と照合。原本同士が同じ誤IDでも確定しない。 |
| [TokiGraph](https://github.com/albert-einshutoin/TokiGraph/tree/397c0304aa1244c6acd6e3c907fed9ce25f6049e) | P1 | 許可範囲内で必要資料の対象IDが揃うかを判定。検索完了だけでは後続に進めない。 |
| [Mochiwaza](https://github.com/albert-einshutoin/Mochiwaza/tree/513c9de710643045dcf5774b33c1cda69feb7092) | P0 | 単体技能と共通の金額・数量抽出を1資料ずつ使用。業務別の換算・合算と対象照合は呼出側が担当。 |
| [EriMichi](https://github.com/albert-einshutoin/EriMichi/tree/d95591ad65ff27ae6c686d228f1316bdccd41fc1) | P1 | 登録したローカルの規則だけを選択。選択不可でもモデルや外部処理へ自動で切り替えない。 |
| [EvalFolio](https://github.com/albert-einshutoin/EvalFolio/tree/6479667b63cf5b2f408ffb119673aa916e00bc11) | P0 | 独立した操作監査と必須条件の充足を分けて確認。監査合格だけで業務の達成を宣言しない。 |

## 再検証と次の検証

[回帰試験](../../../Tests/SuisuiCoreTests/BusinessReviewTests.swift) は各行の `input` のみを実装に渡し、期待値・試験ID・工程表を判定から切り離す。コマンドは `swift test --filter BusinessReviewTests`。試験用のPython判定やモデル推論を呼ばない。

元の30件の依頼文、タスク、資料、期待結果を保持した。前回の説明や試験側で与えていた会議室A、年・指定版、出荷指示、確認済み原本の役割・範囲、検収記録、送達側の台帳を入力データとして明示した。これは構造化された合成条件である。次の一手も比較し、読取完了10件、差分・承認待ちの提示12件、再取得7件、照会1件を確認した。業務全体の実運用完結率には換算できない。

追加の負例には同じ誤った注文番号、原本の再配信と内容変更、部分観測、受領記録の食い違い、年・版の不一致、不正な時刻や数量、期限後の再開を含めた。次の検証では未使用の帳票、訂正履歴、端末間の復旧、実台帳からの収集と出典確認を別々に測る。

## 形式を指定した帳票と再開

2027-01-01 追記。上記の取込版は最初の30件を固定した時点。次の版では各製品のv1通信形式を維持し、検証済みの入力をアプリ内の判定にも渡す。

| 取込元 | 今回の役割 |
| --- | --- |
| [Yomikaji 837bba11](https://github.com/albert-einshutoin/Yomikaji/tree/837bba11971ac172d2f777934978fea2da5bb492) | 現行の証拠での完了と再計画。重複根拠を拒否 |
| [ExecLatch c58aa389](https://github.com/albert-einshutoin/ExecLatch/tree/c58aa389d0dcb1124469f24afca6c320374c1501) | 持ち越した未確定試行と、同一試行の受領を照合 |
| [NemuOki e90ef102](https://github.com/albert-einshutoin/NemuOki/tree/e90ef102ce10c637ce714d79db1f671ced9e543a) | 操作、状態、期限を固定し残手数の巻戻りを拒否 |
| [SenseLint bfdefde9](https://github.com/albert-einshutoin/SenseLint/tree/bfdefde9076de1b523d067c4feecb181c6fad0d3) | 出典・役割・原本・版と対象の一致 |
| [TokiGraph ecc98494](https://github.com/albert-einshutoin/TokiGraph/tree/ecc98494d3095aa97ea3dea58b0c2cc04ee83502) | 再取得した資料版と必要資料の網羅性 |
| [Mochiwaza 0e9323ae](https://github.com/albert-einshutoin/Mochiwaza/tree/0e9323ae4148367dc660f4bfb40ffe969d4bf065) | 金額・数量の表記と重複・競合の検査 |
| [EriMichi 5a276f63](https://github.com/albert-einshutoin/EriMichi/tree/5a276f63a018cfb2689b8fcfa80b815afe573941) | ローカルの処理と規則版が一致する場合だけ選択 |
| [EvalFolio e01b4882](https://github.com/albert-einshutoin/EvalFolio/tree/e01b48827a85d56c9e41d5373ffedeb373c2667e) | 監査と業務完結を分離。独立版で固定分母・累計配賦を検算 |

権限確認済みの原本ごとに `sources[i].format` を指定できる。省略すると従来のラベル付きテキストを読む。明示した `tsv-v1` は見出し1行とデータ1行で1原本。列の順番は自由で、規則の `columns` に定めた日英の見出しを使う。例えば、同じ受領票を表す入力は次の通り。

```json
{
  "task":"sum_receipts", "request":"10個の残数", "target":"d-8", "coverage":"complete",
  "sources":[{"id":"f-1","role":"receipt","subject":"d-8","format":"tsv-v1"}],
  "docs":["Quantity\tReceipt\r\n3 個\tR-12"]
}
```

この例は `remaining_7` を提示する。複数レコード、未定義列、空欄、重複する別名は拒否する。引用符で囲んだ改行やタブの解釈、PDFのレイアウト推定、未知の列名の推測は行わない。テストの新しい10件は合成した別様式。実務帳票の精度の推定には、独立して収集した未使用資料が必要。

- `snapshot` を指定する場合、読取り時の `revision`、ホストが独立に再確認した `currentRevision`、使用した `policyRef`（現在は `rules-v1`）を渡す。対象・権限・原本集合や内容が変われば版を更新する。資料版が異なると完了できない。規則版の不一致は入力を拒否する。
- 図面、注文、ロットについて別管理の原本台帳がある場合は、各 `source.revision` と `originals` の配列を渡す。行のキーは `source, role, origin, authority, revision, value, target`。取込ID、役割、コピー前の原本ID、発行元ID、資料の版、照合する資料上のID、指定対象を表す。コピーや単一の発行元だけで独立した裏付けを増やせない。未指定時は既存の取込IDによる照合に限られる。
- `settle_invite` の端末間引継ぎは `snapshot` と `handoff` を使う。`handoff` は `target, runRef, revision, previous, restored`。独立に保持した元の未確定状態と復元候補を照合する。受領台帳を添えるときはその原本の `ledgerRevision` も必須。新しい版への旧受領の流用を拒否する。引継ぎと新しい期限指定は併用しない。確定時にだけ `recovered` の操作を消し、手数は増やさない。保存と権限の確認は引き続きホストが担当する。
- 入力の整合性が確認できても、任意のJSONの発行元を保証することはできない。[実際のGitHub台帳と端末間試験](field-trial.md#actions-recovery)では取得先、対象、版、実行、試行、ジョブと成功したステップを固定する。
