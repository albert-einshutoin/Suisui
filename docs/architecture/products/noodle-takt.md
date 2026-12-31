# Noodle・TAKT の比較と8製品への反映

2026年12月31日 · [統合設計](README.md) · [固定版と交換手順](packaging-v1.md) · [製品別の固定値](../../../contracts/products.lock.json)

**判断**　完了済みの仕事を安全に再利用し、修正・権限変更・照合待ちがあるときだけ該当する後続を止める。工程の宣言と並列読取はSuisuiが担う。汎用ワークフロー言語、常駐サービス、外部操作の自動再試行、モデルによる承認は追加しない。

| 優先度 | 何を判断するか | 担当 |
| --- | --- | --- |
| P0 | 再入時の停滞、復帰時の二重処理、完了した作業と後続の変更 | [NemuOki](#nemuoki)・[ExecLatch](#execlatch)・[Yomikaji](#yomikaji) |
| P1 | 必須の根拠、抽出範囲、修正後の検証、並列の合流 | [SenseLint](#senselint)・[Mochiwaza](#mochiwaza)・[TokiGraph](#tokigraph)・[EvalFolio](#evalfolio)・[Suisui](#suisui) |
| P2 | 後続の必須工程が使える費用 | [EriMichi](#erimichi) |

**比較条件**　固定した [Noodle 82d2921](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/loop/orders.go) と [TAKT 1157cb9](https://github.com/nrslib/takt/blob/1157cb9112e3956f3ab793b12a7712fb8cc0a02b/docs/workflows.ja.md) のソースと試験を調べた。製品別の記録では、原版から切り出して動かした関数と、比較用に同じ入力を与えた代理規則を分けた。例えばNemuOkiは周期と復帰の対象関数を実行し、TokiGraphは読解に基づく代理規則と比較した。比較例は各製品の責務に合わせた反例で、分母も利用できる証拠も違う。両OSS全体の性能や実運用の障害率は測っていない。

**取込範囲**　各単体の `docs/design.md` と `docs/roadmap.md` に根拠を残した。以下の「単体記録」は各リポジトリのルートからのパス。8件とも共通の5ファイルのうち判断処理だけを更新した。v1、共通Wire、生成型、適合例は維持。新しい入力を必要とする判定はホストが明示して呼び、通常のv1呼出しで追加証拠が取得できるとは仮定しない。

## NemuOki

P0 · [設計](loop/design.md) · [ロードマップ](loop/roadmap.md) · 単体記録 `NemuOki/docs/reentry.md`

[TAKTの周期検出](https://github.com/nrslib/takt/blob/1157cb9112e3956f3ab793b12a7712fb8cc0a02b/src/core/workflow/engine/cycle-detector.ts#L75-L104)と[Noodleの稼働再捕捉](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/loop/reconcile.go#L115-L263)を照合した。自然終了時は再入判定を発火させない。無視する中間工程で観測した進捗も保持する。

固定版の対象関数で遷移18例・復帰12例を再生。周期8例は停滞5、進展2、不明1。再投入候補8例には照会失敗も含まれた。これを実配送とは数えない。Suisuiではホストが渡した判定で新規読取を保留しても、未照合の操作は元のIDで追う。

## ExecLatch

P0・P1 · [設計](harness/design.md) · [ロードマップ](harness/roadmap.md) · 単体記録 `ExecLatch/docs/resume-study.md`

[Noodleの復帰](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/loop/reconcile.go#L198-L263)と[TAKTの工程条件](https://github.com/nrslib/takt/blob/1157cb9112e3956f3ab793b12a7712fb8cc0a02b/docs/workflows.ja.md#L354-L377)を調査した。セッションの有無、工程の合否、本人の承認は別の事実として記録する。照会不能を未送信の証拠にしてはいけない。

同じ20例で、履歴と承認元を補わずにv1を呼ぶ場合の誤許可12/18・照合漏れ8/9に対し、入力準備後は0/18・0/9。受理済みと別の稼働中・不明の配送、複数受理、台帳欠落が併存した場合はホストが `unsettledDeliveries` を返す。再送拒否だけでは後続を解放しない。

## Yomikaji

P0 · [設計](orchestrator/design.md) · [ロードマップ](orchestrator/roadmap.md) · 単体記録 `Yomikaji/docs/amendments.md`

[Noodleの計画変更](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/loop/orders.go#L328-L425)は稼働中の工程と後続の変更を分ける。[TAKTの明示遷移](https://github.com/nrslib/takt/blob/1157cb9112e3956f3ab793b12a7712fb8cc0a02b/docs/workflows.ja.md#L338-L369)で行き先が決まっても、前の成果の有効性は別途必要になる。現在工程の手前に必須の確認を足した案は再計画へ戻す。

固定版の結合関数・遷移関数と合成21例を比較した。A、Bの計42判定で再利用10件、後続だけの変更2件、未照合の保持4件。Suisuiの交換試験では再利用・後続変更・遅着・失効を確認する。計画の上書きや稼働中の処理の停止は行わない。

## SenseLint

P1 · [設計](ontology/design.md) · [ロードマップ](ontology/roadmap.md) · 単体記録 `SenseLint/docs/guards.md`

[Noodleの注文と技能の検査](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/docs/concepts/scheduling.md#L7-L16)と[TAKTの条件選択](https://github.com/nrslib/takt/blob/1157cb9112e3956f3ab793b12a7712fb8cc0a02b/src/core/workflow/evaluation/RuleEvaluator.ts#L21-L45)を確認した。条件の一致は、必要な行がそろい、現在も原記録と一致することを保証しない。

合成30例で正例4件を保持。負例26件を通す件数は、注文正規化相当23、固定枝の全一致相当20・いずれか一致相当25、従来の複数端末照合11、必須行を固定すると0。交換試験では2台分の模擬記録、撤回、原行の未確認を照合する。通常の単一端末に架空の証人を追加しない。

## Mochiwaza

P1 · [設計](agents/design.md) · [ロードマップ](agents/roadmap.md) · 単体記録 `Mochiwaza/research/stages.md`

[TAKTの入力報告](https://github.com/nrslib/takt/blob/1157cb9112e3956f3ab793b12a7712fb8cc0a02b/docs/workflows.ja.md#L1074-L1082)と[Noodleの技能指定](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/docs/concepts/scheduling.md#L62-L80)を調査。役割は会議情報抽出、知識は指定原文、権限は端末内処理、指示は固定した操作、出力は項目と原文位置に限定する。

合成11例で、混入4件は事後検査まで待つとすべて送出済み、うち2件は受理された。新入口は混入4件・欠測1件・未登録1件を交換前に止め、正常5件は出力一致。通常の `MeetingReview.preview` から呼び、日付や版の独立確認も維持する。

## TokiGraph

P1 · [設計](graph/design.md) · [ロードマップ](graph/roadmap.md) · 単体記録 `TokiGraph/docs/provenance-study.md`

[TAKTの生成元の順序](https://github.com/nrslib/takt/blob/1157cb9112e3956f3ab793b12a7712fb8cc0a02b/docs/workflows.ja.md#L1074-L1082)と[Noodleの完了部分の保持](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/loop/orders.go#L328-L425)を比較した。並行修正Aが3、Bが5で完了し、検証が4で始まり8で終わった場合はBの検証を証明できない。

合成24例の誤採用は経路の存在だけなら16、Noodle参考規則14、TAKT参考規則9、来歴照合0。適格6例の取りこぼし0、有限検査1,920状態でも不一致0。記録時と現在の権限版、全入力、報告の版と生成順を照合する。

## EvalFolio

P1 · [設計](evaluation/design.md) · [ロードマップ](evaluation/roadmap.md) · 単体記録 `EvalFolio/docs/verification.md`

[TAKTの実行履歴](https://github.com/nrslib/takt/blob/1157cb9112e3956f3ab793b12a7712fb8cc0a02b/docs/workflows.ja.md#L1074-L1082)と[Noodleの再利用](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/loop/orders.go#L328-L425)を比較。受理の監査と修正の検証を分け、同じ系列で修正完了より後に始まった独立検証を必須枝ごとに調べる。

合成39例・45枝の誤合格は受理だけ37、完了だけの代理規則33、順序と結果の代理規則25、追加採点0。内訳は合格2、不合格18、判定不能19。採点時の報告IDと版を別々に固定する。TokiGraphの現在・記録双方が新しい版でも旧版の採点を使わない。

## EriMichi

P2 · [設計](model-router/design.md) · [ロードマップ](model-router/roadmap.md) · 単体記録 `EriMichi/docs/route-stages.md`

[Noodleの工程設定](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/internal/orderx/orders.go)と[TAKTの処理先解決](https://github.com/nrslib/takt/blob/1157cb9112e3956f3ab793b12a7712fb8cc0a02b/src/core/workflow/provider-resolution.ts)を部分実行して、固定した候補で6方式を比較した。後続の必須工程ごとに品質・通信・同意・期限を満たす候補の最小上限を残す。

合成16条件。上限まで消費する8例は通常1件、Noodle既定相当4件、工程指定・TAKT相当各1件、予約6件が完了。通常から予約で途中保留7→0、換算費用930→820。予測どおりなら完了8→6、選択p95は109.625→144.000 µs。予算100・先行上限80・必須40なら先行候補を除外する。購入や並列案件間の残高拘束は行わない。

## Suisui

**P1 の限定採用**　[Noodleの文書](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/docs/concepts/scheduling.md#L107-L113)には同一グループ内の並行処理が記載される。一方、[候補抽出関数](https://github.com/poteto/noodle/blob/82d2921c52370f23f29086de81ccfb600939c037/loop/orders.go#L195-L236)は稼働中・再捕捉済み・割当済みを除外し、1注文について先頭の待機工程を選んで探索を終える。この関数だけから同時実行の保証は読み取れない。[TAKTの並列集約](https://github.com/nrslib/takt/blob/1157cb9112e3956f3ab793b12a7712fb8cc0a02b/docs/workflows.ja.md#L393-L474)は選択した参加者の結果を集約できる。必須参加者が動的に減ると資料確認の欠落を見逃すため、ホストが先行工程を事前に固定する。

[MeetingReview.workflow](../../../Sources/SuisuiCore/App/MeetingReview+Workflow.swift) の入力は同一範囲内の宣言順の工程、世代、同時数、現在世代と選択原文を再取得する関数。前に宣言した業務IDのみ参照できる。32工程・64辺以内、同時数1〜32。循環、重複、別範囲を読取前に拒否する。世代はホストが編集・権限・観測変更のたびに進める。

- 依存のない読取を同時数まで実行し、ひとまとまりの終了後に次の組を選ぶ。出力は宣言順。後続の開始には全親の終了意図、履行・受理による再送拒否、独立監査の合格が必要。修正後の検証を指定すると、その採点と来歴も必要になる。
- 2枝の合格・違反・不明・欠測の直積16通りで、どちらか一方の合格を許す規則は7通り、両枝の合格を求める規則は1通りだけ通す。実装は直列・並列とも後者に一致。未照合の処理は合流待ちから切り離し、新しい原文を開かず照合を返す。
- 期待した保留はその枝と後続に限る。契約違反、世代変更、取消による例外は一括結果を破棄する。呼出側は利用直前にも現在の権限を照合する。実行・承認・再送・予算の永続的な引当ては行わない。
- [回帰試験](../../../Tests/SuisuiCoreTests/MeetingWorkflowTests.swift)で、受理済みと未確定配送の併存、報告の改版による誤解放を修正前に再現した。IDと版を結合する試案は上限を超えるため撤回し、それぞれ256バイトの組を検査する。

## Integration

[交換試験](../../../script/products/Proof.swift)で実行した処理と対象範囲を分けて記録する。

| 対象 | 確認結果 |
| --- | --- |
| 単体 | 8製品の各担当が単体試験を完了。Suisuiから独立8パッケージをreleaseビルドし、5ファイルずつの一致と適合154件、通信88件を確認 |
| Suisui | 工程9、製品境界31、文書範囲15、ローカル経路22、アーキテクチャ13、Project Boardの実ファイルと権限1、計91件成功。製品検証ツールのPython 18件とセキュリティ回帰検査も成功 |
| 交換 | 1製品ずつ8通り・一括1通りで基準出力と一致。通常の40呼出しと工程試験281呼出し。工程試験は修正後の採点、版変更、再照合、停滞、必須工程の予算を含む |
| 保存済み履歴 | [実務追跡開始時](field-trial.md)の結果区分と版の同異を使った再生で、内蔵版・一括交換版はそれぞれ203/203一致、旧版の注入94/94拒否。会議と旧版は合成。履歴再生は単一プレビューと監査を対象とする |
| 直列と並列 | 全8製品CLIの2枝と合流1件。順序を交互にして各5回。直列の中央値172.70 ms（116.52〜271.91）、同時数2で137.59 ms（64.73〜140.25）。プロセス起動込み。5組中1組は直列が速く、実業務の高速化は未確定 |
| 処理時間 | 内蔵8製品の単一プレビューと監査は各10,000回、5巡の中央値でp50 66.17 µs、p95 81.79 µs、p99 117.71 µs。工程スケジューリング・外部通信・実際のモデル推論は含まない |

**再現**　[独立ビルドと交換試験](packaging-v1.md#直接ビルドと試験)の専用領域とコマンドを使う。工程比較も `proof.sh` に含む。Swiftの対象は下記2組に分けた。実行時に変更された2製品は専用領域で再ビルドし、8組を再照合した。

```sh
~/.local/bin/verify-tmp run "$V" swift test --disable-automatic-resolution --jobs 2 --filter 'MeetingWorkflowTests|ProductBoundaryTests|LocalTriageTests|DocumentScopedAutomationTests'
~/.local/bin/verify-tmp run "$V" swift test --disable-automatic-resolution --jobs 2 --filter 'ArchitectureBoundaryTests|ProjectBoardStoreTests.testArtifactComparisonRequiresLiveWorkspaceAndExactLink'
~/.local/bin/verify-tmp run "$V" python3 -B -m unittest discover -s script/products -v
~/.local/bin/verify-tmp run "$V" ./script/check_security_regressions.sh
```

**次の確認**　実端末間で未確定配送と受理が競合する履歴、実際の工程別の精度・請求、長期の完結率を別々に測る。単体の比較例を実運用の結果には算入しない。新しいワークフローは明示的に呼ぶ読取用の内部機能。通常のUIへの一括適用や外部操作の許可は含めない。
