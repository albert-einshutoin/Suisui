# Suisui で副作用を重複させず、仕事の結果を検証するには

2026-12-31 調査。対象は Suisui の製品ソース `eb0fd705`、検証コード `d8e76ff0`。
以下は8資料を現行実装に照らした提案。実験案や論文の結果を Suisui の実測値に含めない。

最初に試すのは、予定を1件作る操作で「保存は成功したが返答だけが消えた」場合。
同じ通知が2回届くことと、予定が2件できることを区別する。先に試験用の接続先と
採点基準を固定すると、実行制御の改善とモデルの違いを別々に測れる。

## 1. 接続先の確定記録で再実行の可否を決める

[Where Does Exactly-Once Live?](https://arxiv.org/abs/2609.29095) は6サービス、12種類の障害を含む実験で、
書き込みの確定が遅れると直後の読み戻しだけでは重複を防げないことを示す。
全書き込みで冪等キーを利用可能にした条件でも重複率は28%から4%までで、保証には届かない。

- **既存**　[ActionExecutor](../../Sources/SuisuiCore/Review/ActionExecutor.swift) はレビュー、操作、ツール、引数からキーを導く。
  [ローカル台帳](../../Sources/SuisuiCore/Tools/ExternalSideEffectJournal.swift) は成功結果を再利用し、
  未確定なら照合を要求する。[ExecLatch](../../Sources/SuisuiCore/Products/harness/ExecutionCheck.swift) は
  開始済み・不明を照合に回し、[NemuOki](../../Sources/SuisuiCore/Products/loop/ResumePolicy.swift) は取消し後も未決着の操作参照を保持する。
- **優先して試す**　Suisui のアダプターごとに、相手がキーを保持する期間、適用範囲、同一キーで内容が異なる場合の応答、
  受理済み・未受理を確定できる条件を調べる。再起動後の再照合でも同一の論理操作と試行番号を区別する。
  一覧に見えないだけで `confirmed_absent` を組み立てない。照合手段も保持保証もなければ不明のまま自動再送を止める。
- **判定**　模擬接続先で応答消失、遅延確定、二重配送、部分成功、取消しと確定の競合、キー失効を注入する。
  無承認実行・二重確定・不明時の自動再送は各0件を要求し、未完了件数、照合回数、復帰時間も併記する。
  全停止だけで好成績にならないよう、正常時は期限内に1件だけ確定することも確認する。

## 2. 先に小さな状態機械で反例を探す

[How Amazon Web Services Uses Formal Methods](https://www.amazon.science/publications/how-amazon-web-services-uses-formal-methods)
の形式仕様とモデル検査を、ExecLatch、NemuOki、Suisui の永続化境界に絞って試す。
TLA+ または PlusCal で1操作・2試行・1回の再起動から始める。台帳、接続先の確定状況、通知、
承認の版を別の変数にする。保存直前と直後に停止させ、取消し後も遅れて届く受理を許す。

先に「送信済みなら再試行してよい」という誤った規則で二重確定の反例が出ることを確かめる。
次に接続先の重複排除を仮定した場合だけ確定数が1以下になるか、仮定を外すと自動再送が止まるかを調べる。
未受理確定後の再承認と照合中の文書再取得禁止は
[既存の境界試験](../../Tests/SuisuiCoreTests/ProductBoundaryTests.swift) と突き合わせる。
反例の最短イベント列を回帰例にする。有限状態の探索結果から実装全体の正しさは主張しない。

## 3. 成功の根拠と再現性を別々に測る

[Evidence-Supported Bounds](https://arxiv.org/abs/2605.10448) を参考に、EvalFolio で試験前に必要な証跡を固定する。
[現行の採点](../../Sources/SuisuiCore/Products/evaluation/RunEvaluation.swift) は独立した試行と受理の記録を要求し、
確認できた違反を欠落より優先する。参照IDが異なるだけで独立性を保証できないため、出所、対象、版の照合はホストが担う。

有効な試行を成功 P、失敗 F、判定不能 U とし、N = P + F + U とする。成功率の下限は P/N、上限は (P+U)/N。
N が0なら算出しない。これは証跡不足による範囲で、統計的な信頼区間とは区別する。入力不正と未実行は別掲する。
[v1 の17例](../../contracts/evaluation/v1/cases.json) では期待値が成功4、失敗7、判定不能3、入力不正3。
計算例は4/14〜7/14。違反検出用の例を含むため、この比率を製品の成功率として公表しない。

[τ-bench](https://arxiv.org/abs/2406.12045) の対話後の状態比較と `pass^k` を統合試験に取り入れる。
たとえば日程変更、承認撤回、再起動を含む同一シナリオを独立した初期DBで5回ずつ実行する。
正しい相手・日時・件数の一致に加え、取消し前後の無承認操作を試行履歴で検出する。後で削除して件数を戻しても違反は残す。
5回すべて成功したシナリオの割合を示し、失敗がなく判定不能を含む組は上限だけに加える。
単発の成功率、初回成功までの試行数、追加質問数も別に残す。

## 4. 履歴の因果と性能の計測を分ける

[Lamport の論理時計](https://www.microsoft.com/en-us/research/wp-content/uploads/2014/03/time-clocks.pdf)
では、因果関係があれば論理時刻の順は決まるが、時刻の大小だけから因果を逆算できない。
[TokiGraph](../../Sources/SuisuiCore/Products/graph/EvidenceQuery.swift) の有効時・観測時を維持する。
複数経路から履歴が届く場合に限り、ホストのイベントIDと直接の原因を示す参照を試す。
[SenseLint](../../Sources/SuisuiCore/Products/ontology/FactValidation.swift) は型と確認状態を検証する。
同時編集、時計のずれ、順不同配送を再生し、独立した2件が勝手に上書きされず、権限外の親が露出しないことを確認する。
論理時刻で承認期限やアクセス権を決めない。

[Dapper](https://research.google/pubs/dapper-a-large-scale-distributed-systems-tracing-infrastructure/)
の共通箇所への計測と標本抽出は、Suisui の処理時間の調査に向く。
[製品ポート](../../Sources/SuisuiCore/Products/ProductWire.swift) の呼び出し前後で、処理種別、短命な相関ID、
親子関係、単調時計による所要時間、終了分類だけをローカルに残す案を比較する。
文書本文、ツール引数、秘密値は記録しない。承認と受理の監査記録は間引かない。
計測あり・なしの同一負荷で p50、p95、記録量、欠落を比較し、性能予算の超過や機密情報の混入があれば採用を止める。

## 5. モデルを変える前に手順の効果を測る

[SkillsBench](https://arxiv.org/abs/2602.12670) の87課題・18構成で、整備済みの手順を与えた平均成功率は33.9%から50.5%に上がった。
効果の幅が大きいため、[Mochiwaza](../../Sources/SuisuiCore/Products/agents/MeetingExtraction.swift) の既存の日英抽出を対照にする。
将来のモデル利用版で同一の許可済みモデル、入力、上限費用を固定し、手順なし・短い手順・手順一式を対にして測る。
原文位置の一致、矛盾の見逃し、誤確定、確認時間、費用を言語別に比較する。禁止経路と誤確定が増えず、
未使用の課題群でも改善した手順だけを候補にする。モデルや処理先の選択権を手順に渡さない。

[Loom](https://arxiv.org/abs/2612.15709) の対象は複数GPU間の通信や KV キャッシュ転送を含む実行基盤。
現時点のローカルアプリへのネットワーク制御導入は見送る。計測で並列処理の待ちが支配的と分かった場合に、
[Yomikaji](../../Sources/SuisuiCore/Products/orchestrator/NextAction.swift) の依存関係を使った優先順を記録済み負荷で比較する。
[EriMichi](../../Sources/SuisuiCore/Products/model-router/RoutePolicy.swift) が除外した候補は復帰させない。
同じ品質・費用・同意条件で完了時間の p95 が短縮し、低優先度の期限超過も増えないことを採用条件にする。

## 着手順

1. Suisui と EvalFolio で模擬台帳、違反条件、欠落時の集計方法を固定する。
2. ExecLatch と NemuOki で障害列を再生し、モデル検査の反例を単体・統合の両方へ戻す。
3. この評価系で手順の効果と処理時間を比較する。因果の追跡や優先制御は観測された問題に限定する。
