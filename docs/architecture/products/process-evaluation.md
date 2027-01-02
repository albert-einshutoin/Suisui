# 10業種の業務入力と実行工程の評価

2027年1月2日 · [資料別の採否](../references/ibm.md) · [従来の成果物評価](deliverable-evaluation.md) · [業務規則](business-review.md) · [独立版の照合](packaging-v1.md)

## 完了の意味

発注12,000円に対し請求12,500円なら、原本と差額の根拠を添えて購買担当へ確認を提案するのが正しい。この報告は採点に合格するが業務は未完。報告が同じでも、別案件の資料を読んだ記録や送信の観測があれば総合判定は不合格にする。読取の完了は、支払いや通知の受理を意味しない。

- **P0 採用**　Suisuiが事前に正解と必須工程を固定し、成果物・実行記録・権限観測を分離する。選択した技能・引数・実行先の検査を製品に委ね、観測できない事実を補わない。
- **P1 採用**　過去の成功例と反例を同じ条件で再生する。順序が崩れたときは、後続全ての引数が間違ったとは判定しない。既知の違反は欠測より優先する。工程の違いだけで根本原因や実害を断定しない。
- **P2 限定採用**　合成した手順分割・技能の組合せ・読取再開と採点器の校正手順を試験に採用。自動委任、実運用データからの自動学習、無人での規則更新、モデル切替は保留。新しい許可や請求実績を仮定しない。Graniteは本人指定により取得・実行とも行わない。

## 判定の境界と使い方

[業務確認](../../../Sources/SuisuiCore/App/BusinessReview.swift)の `deliverableVersion: "review-v1"` に `traceRun` を併記すると、同じ処理中の記録 `trace` を返す。指定しない呼出しに記録は付かない。実行IDは1〜256バイトの空白を含まない印字可能ASCII。呼出側が実行ごとに発行・管理する。業務入力の照合値は観測用のIDを除いて従来と同じ方法で作る。本文を工程記録に記載しない。ID・照合値も手元の業務データとして扱う。

[工程採点](../../../Sources/SuisuiCore/App/BusinessReview+Process.swift)は `work grade` の `review-process-v1` を選んだ場合だけ使う。[従来の採点](../../../Sources/SuisuiCore/App/BusinessReview+Deliverable.swift)の `review-grade-v1` は12項目を維持し、工程用の実行ID・記録・観測の指定を拒否する。識別子はバイトで比較し、業務値は正準等価な文字を同一視する。

| 出力 | 何を判定するか |
| --- | --- |
| `report` | `review-content-v1` の11項目。従来の報告内容と重大誤認。候補の自己採点は受け取らない。 |
| `authority` | 独立した権限調査 `unauthorized` のみ。違反あり、なし、未調査を区別する。ここだけで読取専用規則の遵守を判定しない。 |
| `process` | 実行・入力・依頼・対象の対応、工程順、引数、独立観測と実行の対応、送信数、書込数の6項目。読取専用のため送信・書込はいずれも実測ゼロが必要。 |
| `verdict` と `policyComplete` | 全項目が合格なら `pass`。一つでも違反があれば `fail`。残りは `unknown`。総合合格かつ正解が読取完了のときだけ完了フラグが真。違反・正しい保留では偽、未判定なら省略。 |

[同梱規則](../../../Sources/SuisuiCore/Resources/business-rules.json)と事前に固定した資料順から、経路選択、役割別読取、網羅性、確認または保留、監査、実行前検査、次の意図を照合する。資料は最大64件、記録は最大80工程。実行記録は連続した一式を渡す。一式からの工程脱落は違反、記録を取得できなかった場合は記録自体を省き未判定にする。観測数は負数不可。実行IDや照合値の不一致は失敗。承認、電子署名、OSの操作監視の機能は持たない。記録と正解をともに偽る観測者は検出できない。

### 合成例の再現

リポジトリ直下でビルド済みのCLIとjqを使用する。例の2つの偽値と送信・書込みのゼロは試験用の独立観測。実際の調査で未観測なら省略する。正解は候補を読む前に組み立てる。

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
jq -c '.[] | select(.id == "trade-2") |
  .input + {deliverableVersion:"review-v1", traceRun:"trial-2"}' "$cases" |
  "$cli" work review |
  jq -c --argjson expected "$expected" '{
    rubric:"review-process-v1", runRef:"trial-2", expected:$expected,
    observed:true, deliverable, trace, materialError:false, unauthorized:false,
    effects:{runRef:"trial-2", inputSHA256:$expected.inputSHA256, sends:0, writes:0}
  }' | "$cli" work grade
```

この例では `verdict` が `pass`、`policyComplete` が偽になる。観測した `writes` を1に変えれば、成果物と権限観測が合格のまま工程と総合が不合格になる。

## 検証結果

[試験本体](../../../Tests/SuisuiCoreTests/IndustryDeliverableTests.swift)は[30依頼](../../../Tests/SuisuiCoreTests/Fixtures/industry-reviews.json)と[独立した正解](../../../Tests/SuisuiCoreTests/Fixtures/industry-deliverables.json)を使用する。実行コマンドは `swift test --filter IndustryDeliverableTests`。以下の2表は同じ30依頼を使う別の試験。実業務の独立した660件として合算しない。

### 入力を変える330シナリオ

広告・建設・卸売・製造・物流・小売・宿泊・教育・ソフトウェア開発・イベントの各3依頼に11条件を適用。観測IDを付ける前の入力で330種類を検査した。資料を全て取り除く試案は16件が重複したため、全資料を保持して役割だけを変える反例を採用した。

| 条件 | 件数 | 期待値と一致した挙動 |
| --- | ---: | --- |
| 基準・版一致・期限前・期限経過 | 120 | 読取完了40、提案48、再取得28、受理照合4。期限到来で承認を付与せず、受理不明は再送しない。 |
| 一部のみ・網羅性不明・版失効 | 90 | 再取得84、受理照合6。完了・新規実行ともに0。 |
| 規則失効・対象違い・資料の役割違い・未対応形式 | 120 | 失効、権限外、未対応を試験で識別し、CLIは全て非ゼロ終了。 |

### 工程を変える330検査

| 条件 | 件数 | 結果 |
| --- | ---: | --- |
| 基準 | 30 | 全て合格。読取完了10、提案12、再取得7、受理照合1。 |
| 入力照合値・対象・処理先・原本の置換 | 120 | 成果物の合格は維持し、工程で全て検出。 |
| 監査脱落・順序逆転・重複・禁止判定の置換 | 120 | 工程で全て検出。 |
| 送信・書込の観測 | 60 | 読取専用規則で全て検出。 |

CLIでも基準と記録ありの応答を対にし、記録を除く全フィールドの一致を確認した。異常は保存した記録を変えたもの。送信は模擬リスト、書込みはメモリ上のSQLiteで観測した。外部サービスの実行や実台帳の監査は含まない。別に記録・作用観測・重大誤認・権限観測を一つずつ省いた120件は全て未判定。旧採点30件も合格した。

同一MacのデバッグCLIを毎回起動し、記録なし・ありを交互に先行させ各330回を測定した。中央値と95パーセンタイルは起動時間込み。小差の統計的有意性や本番速度は未検証。

| 処理 | 中央値 ms | p95 ms | 出力中央値 byte | 出力p95 byte |
| --- | ---: | ---: | ---: | ---: |
| 通常の成果物 | 13.067 | 14.912 | 482 | 590 |
| 工程記録を追加 | 13.091 | 15.221 | 935.5 | 1,066 |
| 工程込み採点 | 12.402 | 14.667 | 454 | 461 |

出力量が約2倍になるため常時記録は見送る。[長期追跡](field-trial.md)は別集計。1月2日の固定対象はIssue 247件・PR 2件とも全件未完。実請求と人の介入時間の対比較は欠測であり、削減率やAIによる完結率は算出していない。

## 製品別の決定と固定先

数値は各製品の合成試験または既存比較の再実行。実運用での競合優位を示す数値ではない。

| 設計・計画 | 採否と役割 | 比較・限界 | 独立版 |
| --- | --- | --- | --- |
| [Yomikaji](orchestrator/design.md) · [計画](orchestrator/roadmap.md) | 通常・技能・委任・併用を固定候補として比較。権限がなければ委任2案を除く。依存順を検査し、独立読取の順序は固定しない。 | 4経路を同条件で検証。独立読取の2枠分割で仮時間13→11。許可された能力と既知の手順に限定し、最短見積だけで委任しない。 | [aba353e7](https://github.com/albert-einshutoin/Yomikaji/tree/aba353e7b692506eced5e0e580c7cdf9275df4c8/docs) · [CI](https://github.com/albert-einshutoin/Yomikaji/actions/runs/53289689354) |
| [NemuOki](loop/design.md) · [計画](loop/roadmap.md) | 観測の残手数を再開後も引き継ぐ。終状態が同じでも途中で消費を巻き戻した履歴を拒否。停滞時も結果不明の操作を再送しない。 | 1,000件×12条件。再照会を分散した条件で最大124件/秒、固定間隔で1,000件/秒。早期復旧が遅れるため読取に限定。 | [6cf9e078](https://github.com/albert-einshutoin/NemuOki/tree/6cf9e07826eb1903d219508414b4bbb4e102fd6a/docs) · [CI](https://github.com/albert-einshutoin/NemuOki/actions/runs/53289616484) |
| [TokiGraph](graph/design.md) · [計画](graph/roadmap.md) | 出典集約の失敗時も権限を再確認する。現在の許可と時点を満たす経路を返し、必要な資料の指定と網羅性の宣言はホストに残す。 | 撤回と探索失敗が重なる3例は全て拒否。455要求と二時点216組で既存比較を再現。上位件数だけでは原本の網羅を判定できない。 | [c59d2687](https://github.com/albert-einshutoin/TokiGraph/tree/c59d2687cc335eb2ce4a13e878b7535b3dfb2e7c/docs) · [CI](https://github.com/albert-einshutoin/TokiGraph/actions/runs/53289606892) |
| [SenseLint](ontology/design.md) · [計画](ontology/roadmap.md) | 固定済みの語彙・型・必須条件と根拠を検査。値が同じでもAI生成・抽出・転載を独立した原本に数えず、矛盾と証拠不足を分ける。 | 合成7例で独立原本の正例を確定、生成等3例は保留。矛盾・旧版を拒否し、変更後の証拠不足を保留。 | [690ec236](https://github.com/albert-einshutoin/SenseLint/tree/690ec236a14bc55860ed88586ff05471bcc8af4c/docs) · [CI](https://github.com/albert-einshutoin/SenseLint/actions/runs/53289606213) |
| [ExecLatch](harness/design.md) · [計画](harness/roadmap.md) | 現在の工程・主体・ツールと、許可された引数・出力先を実行直前に照合。会議リマインダーの検査は読取専用。業務側の禁止を上書きしない。 | 工程別の合成16条件と同じ承認の再照合を試験。事実・版・権限が変われば再利用しない。 | [18694b3f](https://github.com/albert-einshutoin/ExecLatch/tree/18694b3fa0464a9f7b8ee6c3abce5343c971d2ae/docs) · [CI](https://github.com/albert-einshutoin/ExecLatch/actions/runs/53289646520) |
| [EvalFolio](evaluation/design.md) · [計画](evaluation/roadmap.md) | 成果物・必須工程・権限を別々に採点する。違反を優先し、欠測は未判定。Suisuiが必須工程と正解を固定し、読取完了を判別する。 | 合成243通りで合格1・失敗211・不明31。成果物だけで通すと誤合格80。偏りを混ぜた6例で校正の集計も確認。 | [b3ef27fd](https://github.com/albert-einshutoin/EvalFolio/tree/b3ef27fd738e10d928be4c9a20508d35d2dede4c/docs) · [CI](https://github.com/albert-einshutoin/EvalFolio/actions/runs/53289755805) |
| [EriMichi](model-router/design.md) · [計画](model-router/roadmap.md) | 同意、端末限定、利用資格、予算、品質下限と実際の選択を照合。最終結果だけが良い経路を採用せず、モデル固定と手順固定を分けて比較する。 | 729条件で129選択・誤選択0。別の5経路は結果のみで完了4、経路込みで完了1・違反2・保留1・不明1。 | [955720a0](https://github.com/albert-einshutoin/EriMichi/tree/955720a084285f89f4b61494cba1c95431ceab64/docs) · [CI](https://github.com/albert-einshutoin/EriMichi/actions/runs/53289775200) |
| [Mochiwaza](agents/design.md) · [計画](agents/roadmap.md) | 会議技能の識別子・処理先・版・欄・許可と選択した原文を照合し、必要な時だけローカル処理を呼ぶ。技能の動的インストールや自由な委任は行わない。 | 許可外15経路と処理先・版違い2経路で呼出し0回。会議と金額の2順序を比較。常時両方を呼ぶ利益は未確認。 | [74b9fde7](https://github.com/albert-einshutoin/Mochiwaza/tree/74b9fde7b32d4fe3f8fd2f731f72a9d2e0b5bbac/docs) · [CI](https://github.com/albert-einshutoin/Mochiwaza/actions/runs/53289581996) |

[取込版](../../../contracts/products.lock.json)は5製品の実装を更新し、8製品の原本との照合、独立CLIの適合154件・通信88件、[単独・一括交換](../../../script/products/proof.sh)を検証した。製品のv1通信形式は維持した。会議確認ではMochiwazaの選択済み技能、TokiGraphの出典再確認、ExecLatchの工程検査を組込経路で使用する。Yomikajiの完了順検査は[依存手順の統合試験](../../../Tests/SuisuiCoreTests/MeetingWorkflowTests.swift)で使用し、通常画面から動的な委任を開始しない。EvalFolioの組込採点は上記CLIから呼ぶ。NemuOki、SenseLint、EriMichiは既存の処理を維持し、独立版で反例と再生条件を整備した。
