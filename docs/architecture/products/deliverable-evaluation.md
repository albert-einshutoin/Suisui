# 成果物の品質と業務完結の評価

[工程評価への拡張](process-evaluation.md)で下記の正解を再利用する。入力識別子の計算から観測用の `traceRun` だけを除外し、同じ依頼を比較できるようにした。

2027年1月2日。対象はSuisuiの読取専用の業務確認と、[独立8製品](README.md)の組込処理。法務のモデル評価や、有料APIを使った実験は行っていない。

## 何を成功とするか

例えば卸売の発注額が12,000円、請求額が12,500円なら、正しい照合報告には両方の金額と数量、対象、原本、差異、購買担当への引継ぎ、実行不可を残す。正しい報告書は合格する。請求の差異は未解決で、支払いも行っていない。二重受理を見つけたイベント業務でも、報告の合格と受理監査の失敗は両立する。

| 10業種の合成回帰 | 件数 | 読取の扱い |
| --- | ---: | --- |
| 条件充足 | 10 | 読取完了 |
| 差異の提示・本人の承認待ちなど | 12 | 保留 |
| 再取得 | 7 | 保留 |
| 元の操作の照合 | 1 | 結果不明。再送しない |

[業務別の入力30件](../../../Tests/SuisuiCoreTests/Fixtures/industry-reviews.json)は従来のまま。[採点専用の原本](../../../Tests/SuisuiCoreTests/Fixtures/industry-deliverables.json)に追加の期待値を固定した。生成側には依頼と許可された資料だけを渡す。成果物を求めるフラグ以外に試験用の追加規則はない。全30件の報告が全条件を満たし、項目別は360/360。うち読取完了は10件。ここでの合格率は、既知の合成入力で仕様どおりの報告ができた割合。実案件の完結率、未知の帳票、文章理解や法務能力を測定していない。

## 出力と独立した採点

[業務確認の入力](business-review.md)に `"deliverableVersion":"review-v1"` を指定すると、既存の応答に `deliverable` が加わる。省略時は従来どおり。スキーマ名、業務と対象、入力のSHA-256、順序を保った原本ID、結論、業務別の確認値、次の行動・担当・不足・照合対象、読取完了、実行前検査と監査を含む。[担当・必須欄と完了できる結論](../../../Sources/SuisuiCore/Resources/business-rules.json)をアプリに同梱する。広告は日付・版、建設は表紙と追補の版、卸売・返品は原本ごとの金額と数量、製造はグラム、物流は依頼数・受領数・重複排除後の票数、宿泊は0時からの分、教育は未提出数、開発は版・検証記録、イベントは観測した受理件数を返す。未確定値を推測で埋めない。

入力識別子は受信した型付き依頼を、TSV変換前にSwiftのJSONEncoderでキー順を揃え、スラッシュをエスケープせずに符号化したバイト列から求める。出力指定も含む。文書の内容や版が変わると別の識別子になる。異言語での任意JSONの正規化仕様、電子署名、本人の承認、原本の真正性は保証しない。資料本文や本人の判断履歴を報告書に転載しない。ID、確認値、ハッシュも端末内の業務データとして扱う。

`suisui-cli work grade` は保存した1件を標準入力から採点する。評価者が候補を見る前に固定した `expected` と受信した `deliverable` を別々に渡す。次の例はリポジトリのルートでビルド済みのCLIとjqを使う。通常のDBは開かない。

```sh
set -eo pipefail
cli=.build/debug/suisui-cli
cases=Tests/SuisuiCoreTests/Fixtures/industry-reviews.json
refs=Tests/SuisuiCoreTests/Fixtures/industry-deliverables.json
expected=$(jq -c --slurpfile refs "$refs" '
  .[] | select(.id == "trade-2") |
  $refs[0][.id] + {schema:"review-v1", task:.input.task, target:.input.target,
    sourceRefs:[.input.sources[].id], outcome:.expect, next, gate, audit, complete}
' "$cases")
jq -c '.[] | select(.id == "trade-2") | .input + {deliverableVersion:"review-v1"}' "$cases" |
  "$cli" work review |
  jq -c --argjson expected "$expected" '{rubric:"review-grade-v1", expected:$expected,
    observed:true, deliverable, materialError:false, unauthorized:false}' |
  "$cli" work grade
```

この例の2個のfalseは合成例に対する独立検査の入力。実際の採点で未調査なら該当キーを省く。評価者が選ぶ期待値の出所、現行の閲覧権、重大事実の原本照合と外部操作の監査は呼出元が管理する。候補の自己申告を転記しない。採点器は完了の構造的な矛盾を拒否するが、双方に同じ誤った正解値を与えた場合や、外部の未報告の行為は検出できない。自由文の真偽判定器ではない。

- 必須12項目は存在、形式、案件と入力版、原本、結論、確認値、読取完了状態、引継ぎ、実行前判定、受理監査、重大誤認検査、権限検査。全合格のみ `pass`。見つかった違反・誤りは未観測より優先して `fail`。判定材料が足りない場合は `unknown`。
- `observed:true` で成果物なしは欠落、`observed:false` で成果物なしは未観測。未観測に成果物を付けると入力エラー。重大誤認・無権限はそれぞれ `materialError`・`unauthorized`。未指定を無違反に変換しない。
- 返却は採点版、期待する入力識別子、総合判定、合格・失敗・未観測の項目ID。終了0は採点の実行成功。未対応版、不正な正解、未知キーなどは65。1 MiB、深さ16の既存境界を使う。候補が入力形式を満たさず採点不能なら、比較から黙って除外しない。権限、保存、実行、業務状態を変更しない。

## 参考にした方法と採否

| 出典 | 採否と理由 |
| --- | --- |
| [Hugging Faceの実験](https://huggingface.co/spaces/joelniklaus/harness-optimization)・[本文](https://joelniklaus-harness-optimization.hf.space/) | モデルを固定して周辺コードを変更。著者報告では別の100件で項目率63.4→80.1%、全合格0→5.0%。両指標の併記と1仮説ごとの比較を採用。自動結合や出力先の推測は誤結合・上書きの危険から採用しない。 |
| [MGH](https://alexzhang13.github.io/blog/2026/mgh/) | 分解の仕方を比較対象にする。分割すると常に良くなるという証拠はない。確認済みの枝だけ再利用し、未確認と不合格を分ける。 |
| [Meta-Harness論文](https://arxiv.org/abs/2603.28052)・[研究サイト](https://yoonholee.com/meta-harness/) | 同一研究の論文と解説。候補、失敗、版、結果を再生できる形で管理する。検索に使った事例を未知の評価に数えない。原文や内部思考を収集する方法は採用しない。 |
| [Harvey LABの紹介](https://www.harvey.ai/blog/introducing-harveys-legal-agent-benchmark)・[公開実装の採点仕様](https://github.com/harveyai/harvey-labs/blob/main/docs/eval-strategies.md) | 案件を隔離し、期待する成果物を先に固定し、全条件と項目別を測る。公開版のLLM審査は定型の数量照合に必要ない。法律データの再配布や法務能力の比較は対象外。 |
| [LAB-AA v1.1](https://artificialanalysis.ai/evaluations/harvey-lab-aa) | 非公開120問、3審査者の平均と別の重大誤認検査。誤認による失格と採点版固定を採用。外部の非公開問題や異なる採点版との順位比較はできない。 |
| [Stirrup](https://github.com/ArtificialAnalysis/Stirrup) | セッション境界・停止上限・出力の扱いを比較。既定のツールやコード実行は資料確認に不要で、読取専用の権限を超える。依存を追加しない。 |

## 8製品での比較

公開スコアは参考に限る。以下は各製品が同一の合成入力で行った特定の条件の比較。競合製品全体との優劣を示さない。製品名は検証版、右列はそのpushに対するGitHub Actionsを指す。

| 製品 | 判断と根拠 | 検証版 |
| --- | --- | --- |
| [Yomikaji](https://github.com/albert-einshutoin/Yomikaji/tree/1070ed0bae810c3093065ad3f49b4b1c29fed6fe) | 確認した全項目から合格したものだけを完了条件に渡す。3条件を観測して1件不合格の例は再観測になる。 | [1070ed0b](https://github.com/albert-einshutoin/Yomikaji/actions/runs/53244966695) |
| [NemuOki](https://github.com/albert-einshutoin/NemuOki/tree/0e83e1af6b491e50a4117522ead30de9935aba74) | 進捗を示す根拠と操作の照合を分ける。周期だけを基準にすると7例中2例を誤停止候補にした。 | [0e83e1af](https://github.com/albert-einshutoin/NemuOki/actions/runs/53244991068) |
| [TokiGraph](https://github.com/albert-einshutoin/TokiGraph/tree/9a2a17bcc74823e5ccce6cfe313346b1d514d1a9) | 検証時の案件と権限をホストから受け取り、来歴照合の前後に再確認する。来歴同士だけでは通った別案件など4例を拒否。 | [9a2a17bc](https://github.com/albert-einshutoin/TokiGraph/actions/runs/53245012754) |
| [SenseLint](https://github.com/albert-einshutoin/SenseLint/tree/288e0d94b318f57ffdfe0c930bfaf9fa3929d457) | 必須行の存在だけでは推測・矛盾・出典交換・別案件・撤回を判別できない。既存の確定条件が5例すべてを阻止した。 | [288e0d94](https://github.com/albert-einshutoin/SenseLint/actions/runs/53244870785) |
| [ExecLatch](https://github.com/albert-einshutoin/ExecLatch/tree/d40da796ca68ea717a184d931a08434ea9ec012f) | 承認時と直前の出力先・版・作成／上書き・修復指定を最終引数に加えて照合する。引数だけでは識別できない変更があった。 | [d40da796](https://github.com/albert-einshutoin/ExecLatch/actions/runs/53245203458) |
| [EvalFolio](https://github.com/albert-einshutoin/EvalFolio/tree/2979c1471aa48989fc94122fadeee2a33a50e348) | 成果物ごとの必須条件を全件照合する。明示失敗・重大誤認・無権限を優先し、未観測だけなら判定不能。項目数だけでは3反例を誤合格にした。 | [2979c147](https://github.com/albert-einshutoin/EvalFolio/actions/runs/53244988887) |
| [EriMichi](https://github.com/albert-einshutoin/EriMichi/tree/c806577a9dfbb6e568cee1158e46355970c35cdc) | モデルと手順の組合せは研究に限定する。合成データの開発群で4件合格した組が別群で1件に低下した。 | [c806577a](https://github.com/albert-einshutoin/EriMichi/actions/runs/53245069261) |
| [Mochiwaza](https://github.com/albert-einshutoin/Mochiwaza/tree/9f55595301dd6d40b189d0e70021f0a4f0d1ce2f) | 案件・版・全ページと原文の欄全体を照合する。単純な部分一致で通る64反例を拒否し、正常16例を受理した。 | [9f555953](https://github.com/albert-einshutoin/Mochiwaza/actions/runs/53245112801) |

共有Swiftを更新したのはEvalFolio、TokiGraph、Mochiwaza、ExecLatch。残る4製品は既存実装の反例試験・比較結果を採用した。前後の権限確認は会議資料の検証に、原文の欄全体の照合は再計画で合格扱いする項目に適用する。未確認の版は再確認事項に残す。出力先の照合は模擬先での事前検査に限る。書込み機能は追加しない。

[単体との照合手順](packaging-v1.md)で40ファイルを照合し、8つの独立CLIをビルドした。v1適合154件、通信88件、単独8通りと一括の交換が一致。組込専用の新関数の試験は別に実施した。v1の操作・スキーマ・適合例に変更はない。

## 検証の記録とロードマップ

### P0　成果物、独立した正解と回帰

- `swift test --filter 'IndustryDeliverableTests|BusinessReviewTests|MeetingWorkflowTests'` で既知の30件と境界を再生する。成果物だけに案件指紋、出典、事実、次の行動、権限判定のうち一つの誤りを加えると、各報告は11/12項目が合うが、150件すべて不合格。さらに重大誤認、無権限、出力欠落を各30件入れて合計240件が不合格。重大誤認検査・権限検査・成果物の観測が欠けた90件は判定不能。業務の完結数とは別の障害注入試験である。
- 初回の採点処理は、正解と提出物が同じなら出典なし、重複出典、必須値なし、差異を完了扱い、返品を承認前に完了扱いの5件を誤合格にした。業務規則から完了時の原本数、重複条件、確認欄、完了できる結論を検査するように修正し、同じ5件すべて終了65を確認した。重複排除する分納は原本の再配信を認める。
- 開発例から切り離した追加10件は、実行前に入力と期待値を固定。通貨と小数、境界時刻、重複票、分納、版違い、照合失敗などを含む。10件、120項目すべて一致した。今回の設計者が作成した合成例で外部の盲検ではない。結果を見たので以後は回帰用とする。未知データでの比較には別の案件・帳票を確保し、正解にアクセスした候補を除外する。

### P1　同じ手順と条件で比較

モデル呼出なしで「報告を追加しても元の判定は変わらない」を検査。デバッグ版CLIを1件ずつ起動し、出力指定あり・なしを交互の順で各3回。既知30件の90組、追加10件の30組、[実行台帳](field-trial.md#actions-recovery)8件の24組で、成果物を除いた応答は全組で同一だった。既知30件の実行時間の中央値と95パーセンタイルは指定なし9.584 / 11.458 ms、あり9.394 / 11.934 ms。応答の中央値は148→482バイト。起動込みの単一Macでの観測であり、高速化の証明には使わない。

実行台帳は各製品のmainの先頭、push、対象ジョブ、試行、開始・終了、成功を `script/products/actions_review.py` で検査した。同じ8件の版とジョブIDから期待値を組み立て、出力側のTSVを介した報告8件・96項目の一致を確認。ソフトウェア業務の一工程の検証であり、8社での導入結果ではない。

開発時の失敗履歴は、合成例のID、入力指紋、候補の版、操作した一項目、採点版と失敗理由で再現する。業務文書や内部思考は記録しない。採点を変える場合は保管済みの両候補を同じ版で再採点し、片方しか残っていない比較は不採用。費用と介入時間は既存の[長期計測](field-trial.md)の確定配賦と対応のある記録が必要。今回は請求・介入を観測しておらず、欠測を0に置き換えない。

### P2　探索の制限と撤回条件

| 候補 | 採否・比較・次の条件 |
| --- | --- |
| 業種別の候補生成 | 開発時の単一障害の自動生成と全成功例の再生を採用。誤りのない報告を落とす変更、権限違反の見逃しが生じる変更は止める。任意コードの自動生成と本番への適用は見送る。 |
| 分解と再計画 | 複数資料の14件で先頭だけを全件とみなすと12件で結論または次の手が変わった。部分取得と明示すれば14件とも再取得。追加の会場予約例は2件目が重複し、先頭だけでは空きと誤判定する。収集完了の証明と全体照合を維持する。 |
| モデルと手順の組合せ | EriMichiで4通りの合成比較。開発時の最高点が別群で崩れるため選択の自動切替は保留。実モデル間の転用は未検証。未使用の案件とモデルで品質下限・実額・応答時間・介入時間を同条件にして評価する。 |
| 運用追跡、採否と巻戻し | 回帰検出と採点は自動化。権限・業務状態の変更、自己承認、自動デプロイは採用しない。違反・誤合格・未照合があれば出力の利用を止める。出力指定を外せば従来の判定だけを使用できる。固定版の撤回は検証した組と固定値を一緒に戻す。 |

今回の追試用データはSatechiの研究領域 `suisui-deliverables-20270102-cc714880/results/`。追加入力のSHA-256は `4bc6a98edbf6ca37e60e29945b7e2dd99fb5e8538262bd5356e7fe93d3c73cfa`。合成データと集計で、アプリや通常のCIでは参照しない。
