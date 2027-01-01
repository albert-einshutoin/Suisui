# Graph｜関係を時点と根拠からたどる

[資料一覧](README.md) · [Ontology](ontology.md) · [Agents](agents.md) · [Evaluation](evaluation.md)

## TokiGraphで採る着想と検証

Martin Fowlerの二時点履歴に、現在の権限の検査を加える。[IBM Db2](https://www.ibm.com/docs/en/db2/12.1.x?topic=bt-querying) の業務時とシステム時は比較軸になる。記録時刻と個別の観測者が知った時刻は区別する。

**統合判断**　現在の同じ権限範囲で2回照会し、経路と出典の差を説明する。途中の全変更や資料受領は別に確認する。専用差分APIの公開と、古い結果だけを絞り込む方式は採らない。 [設計と実測の範囲](../products/graph/design.md) · [次の比較と撤回条件](../products/graph/roadmap.md)

**資料のたどり方**　初回の11項目に独立リポジトリの資料ID（R01–R11）を付した。`TokiGraph/docs/references.md` で、各IDから固定版・採否・限界・実験方法を確認できる。比較記録は E0–E4。以下の試験案には今回の比較で見送った方式も含む。

**可視性の再検証**　[保存記録](README.md#比較記録の所在) の `initial.json` から元の72要求を再生した。修正後の単体CLIは `projection.json` の可視辺だけの対照群と72件すべてで一致。不可視辺だけを変えた54組で差がなく、12件の完全回答では独立に列挙した全経路・出典参照が一致した。実際の認可や応答時間からの推測は検証外。再現手順は `TokiGraph/docs/references.md` のE4。

## 当初の比較課題

**最初の問い**　15:04に届いた通知で、PDFが14:58に受信されていたと分かった。15:00に何が起きていて、その時点でSuisuiは何を知っていたか。

最初に Bitemporal History と SQLite の再帰クエリを読む。特定の会議から依頼・スレッド・添付へ進む小さな問いに、根拠を落とさず答えることを優先する。

## OSSと実装の読みどころ

| 実装 | 着目点 | 比較での役割 |
| --- | --- | --- |
| `R01` [SQLite](https://github.com/sqlite/sqlite) · [public domain](https://www.sqlite.org/copyright.html) | 関係表、インデックス、再帰CTE。 | 最初の基準。経路が決まっていれば通常の JOIN で足りるか測る。 |
| `R02` [NetworkX](https://github.com/networkx/networkx) · [BSD-3-Clause](https://github.com/networkx/networkx/blob/main/LICENSE.txt) | [all_simple_paths](https://networkx.org/documentation/stable/reference/algorithms/generated/networkx.algorithms.simple_paths.all_simple_paths.html) の深さ上限。 | 小さな人工グラフで期待経路を列挙する。密なグラフでは経路数が急増するため規模を限定する。 |
| `R03` [Graphiti](https://github.com/getzep/graphiti) · Apache-2.0 | 時間とともに更新されるエージェントの知識グラフ。 | 日程変更、後から到着した訂正、矛盾する情報の寿命を比較する。 |
| `R04` [Oxigraph](https://github.com/oxigraph/oxigraph) · MIT / Apache-2.0 | RustのRDFストアとSPARQL。 | 関係の種類を増やした際のクエリ記述量、端末上の索引サイズ、更新費用を比較する。 |
| `R05` [Microsoft GraphRAG](https://github.com/microsoft/graphrag) · MIT | 文書群の構造化と要約。 | 「最近の未解決事項の傾向」のような全体質問用。個別資料の未着判定からは切り離す。 |

## 論文

- `R06` [Zep: A Temporal Knowledge Graph Architecture for Agent Memory](https://arxiv.org/abs/2501.13956)（2025） — 時間変化を持つエージェント記憶の例。日程の変更前後で同じ会議IDを引き、各時点の根拠が返るかを試す。著者らのシステムでの評価結果として読む。
- `R07` [LongMemEval](https://arxiv.org/abs/2410.10813)（2024） — 知識更新、時間推論、回答を控える能力を含む評価。旧日程を誤答するケースと「確認できない」と返すべきケースを別集計する。
- `R08` [From Local to Global: A Graph RAG Approach to Query-Focused Summarization](https://arxiv.org/abs/2404.16130)（2024） — 文書集合全体への質問と要約を扱う。局所的な経路検索とは評価課題が異なる。

## 技術レポート・仕様

- `R09` [Martin Fowler — Bitemporal History](https://martinfowler.com/articles/bitemporal-history.html) — 事実が有効な時間と、それを記録した時間を分ける。過去の判断と遅れて判明した事実を両方説明する手掛かり。
- `R10` [W3C — PROV-DM](https://www.w3.org/TR/prov-dm/) — 事物、活動、責任主体、派生関係の表現。資料の版、抽出処理、根拠への逆引きに必要な要素を選ぶ。
- `R11` [SQLite — The WITH Clause](https://www.sqlite.org/lang_with.html) — 再帰の終了条件と `LIMIT` の意味を確認する。件数上限で打ち切った検索は網羅済みと扱わない。

## Suisuiでの比較案

**既存の足場**（`1f0d6f8c`）　`Sources/SuisuiCore/Knowledge/WorkspaceQuestionRetriever.swift:91–105` は質問への回答を続けられるよう、知識検索の失敗を空配列に変換する。この結果だけから「資料がない」と推定すると、障害時にも催促を出してしまう。

**単体の境界案**　`query(scope, validAt, knownAt, pattern, limit) → bindings, evidenceRefs, coverage, sourceRevision`。添付設計の `asOf` を必要な場合に二つの時刻へ具体化する。閲覧権限は問い合わせ時にも適用する。索引は原本・履歴から再構築できるようにし、撤回と権限変更を反映する。

| 固定する条件 | 返すべき情報 |
| --- | --- |
| `validAt=15:00`、`knownAt=15:00`。受信通知はまだない | 15時時点に記録済みの根拠だけを返す。観測が未完なら `partial` または `unknown`。 |
| `validAt=15:00`、`knownAt=15:05`。14:58受信の証拠あり | 指定PDFの受信と原本の版を返す。当初の判断履歴は維持する。 |
| 探索上限に到達、取得障害、アクセス拒否 | 順に `partial`、`unknown`、権限エラー。いずれも未着の根拠にはできない。 |
| 資料の撤回後に索引を再作成 | 旧版を現在有効な根拠として復活させない。権限外の経路や件数も返さない。 |

照合用の小さな正解集合で経路と出典の正確さを確認し、規模別に更新時間・検索p95・再構築時間・保存量を測る。完全な範囲の空結果は、指定した照会条件で経路が見つからなかったことだけを示す。受領・未着はホストが別の証拠で確認する。
