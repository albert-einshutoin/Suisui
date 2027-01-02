# TokiGraph 設計書（Graph）

**2027-01-02・[IBM資料と工程評価](../process-evaluation.md)（P0・P1）**　出典集約の失敗時も権限を再確認する。現在の許可と時点を満たす経路を返し、必要な資料の指定と網羅性の宣言はホストに残す。 [TokiGraphの設計](https://github.com/albert-einshutoin/TokiGraph/blob/c59d2687cc335eb2ce4a13e878b7535b3dfb2e7c/docs/design.md)

**2027-01-02・[成果物評価](../deliverable-evaluation.md)**　検証時の案件と権限をホストから受け取り、来歴照合の前後に再確認する。来歴同士だけでは通った別案件など4例を拒否。 [TokiGraphの記録](https://github.com/albert-einshutoin/TokiGraph/blob/9a2a17bcc74823e5ccce6cfe313346b1d514d1a9/docs/design.md)

**2027-01-02・[判断の引継ぎ](../cookout-decisions.md)（P1）**　明示された置換と依存を別々にたどる。先行判断が失効した場合は依存先の再評価を要求し、後継の判断を巻き込まない。

**2027-01-01・[業務規則](../business-review.md)（P1）**　許可範囲内で必要資料の対象IDが揃うかを判定。検索完了だけでは後続に進めない。

**2027-01-01・[統合範囲](../model-free.md)**　時点間の経路と出典の差を調べる。権限世代が変われば照合を破棄し、打切りから削除を推定しない。 [TokiGraphの正本](https://github.com/albert-einshutoin/TokiGraph/blob/main/docs/design.md)

**P1 発生単位の来歴**　許可された完全な経路を確定原因・版・発生IDごとに束ね、出典を保持する。経路の増加を再発と数えない。 [haroの比較とSuisuiの適用範囲](../haro.md)

[8製品の一覧と共通条件](../README.md) · [開発ロードマップ](roadmap.md) · [調査資料](../../references/graph.md)

**P1 の工程連携**　`verifyProvenance` は同じ実行系列、権限の版、全入力の版と生成元、検証開始、報告の完了順を照合する。再開できる成果でも、完了印や表示名だけでは検証済みとして扱わない。採点はEvalFolioが担う。 [Noodle・TAKTの比較と採否](../noodle-takt.md#tokigraph)

**実務追跡**　業務と始点を別々に束縛し、照会時と返却前に権限を再確認する。 [実装と検証範囲](../field-trial.md#tokigraph)

**独立版との連携**　可視経路にだけ探索予算を使う。記録時点と有効時点を分けて照会し、因果関係は別に検査する。辺の並びは始点ごとに決める。 [公開データと競合比較](../field-comparison.md#tokigraph) · [交換試験](../packaging-v1.md#independent-20261231)

**長期業務での判断**　同じ閲覧範囲と版で経路を分割回収する。途中失敗や閲覧撤回をまたいで部分結果を完全とみなさない。 [根拠と適用範囲](../continuity.md#tokigraph)

## 担当と連携

**役割**　「いつ有効だったか」と「いつまでに知り得たか」を区別し、関係を出典付きで再現する。AIの記憶と人による事後検証は、この照会を共用できる。

**実装済み**　[`graph/query/v1`](../../../../contracts/graph/v1/schema.json)。ホスト提供の辺・対象版・`validAt`・`knownAt`・探索上限から、依頼→スレッド→資料の2段をたどる。候補、辺ID、出典、網羅性と打切り理由を返す。永続索引の構築、知識の自動抽出、二つの結果の差分APIは未実装。

**受け渡し**　ホストが現在の閲覧権限を適用し、必要に応じてMemory Pagerで候補を探しQZTで原文を照合する。ホスト経由でSenseLintが候補の意味を検証する。資料受領の最終判断はホスト。不可視の経路を公開せず、部分探索の空集合を未着と解釈しない。

**確認できる例**　[適合例](../../../../contracts/graph/v1/cases.json) の `late-arrival`、`before-known`、`revoked`、`unknown-projection`、`visible-budget`、`hidden-bad-period`、`hidden-duplicate`。

**実装時の判断（2026年12月30日）**　`MeetingReview.compareEvidence` は現在と過去の `knownAt` を同じ `validAt`・版・可視辺で比較する内部操作。組み込み時は可視索引だけを共有する。交換時は同じ登録先にv1を2回要求し、各応答を検証する。比較の結果は資料の確定や操作の承認に使わない。 [今回の統合記録](../packaging-v1.md#research-integration) · [先行実験](../language-trials.md#graph)

**実際の利用先**　Suisuiのプロジェクト画面が、選択中のプロジェクトに直接登録された成果物のリンク1件を照合する。登録時刻を起点に現在と24時間前を比較し、現在のフォルダ許可と可読性を毎回確認する。タスク経由の推定、過去のファイル内容の復元、受領判定は対象外。

**初回の言語・方式比較**　Swiftを維持する。Swift・Rust・C++の走査と隣接索引は各229組で一致した。1,024辺・64スレッドの二時点比較でSwiftの探索は0.654 ms、公開API全体は26.710 ms。単純なSQL結合は216照会中20件で完全性を誤判定したため、訪問順と予算による打切りを保存する。 [比較と採否](../language-selection.md)

**設計判断と理由（2026年12月30日）**　現在の同じ権限範囲で2回照会し、経路と出典の差を説明する。途中の全変更や資料受領は別に確認する。専用差分APIの公開と、古い結果だけを絞り込む方式は採らない。

**検証の範囲**　TokiGraph単体は全辺のIDと期間を検査し、可視辺だけを索引に加える。不可視辺の追加で探索の打切り位置が変わると、存在を推測できるため。72照会で応答差が34/54組から0/54組、経路差が3/54組から0/54組になった。Suisuiは送信前に全体の上限・重複ID・期間を検査し、不可視辺を取り除く。網羅性は現在の許可範囲で判断する。 [資料と判断の対応](../../references/graph.md) · [統合での採用条件](roadmap.md)

**交換時の検査**　経路の存在だけでは、予算超過や経路の欠落を隠した完全回答を検出できない。交換先からの回答に限り、同じv1入力・順序・上限で再評価して突き合わせる。旧 `restricted` や経路・出典・網羅性・理由の不一致は資料を開く前に拒否する。組み込みの直接呼び出しは評価1回。

**本人に判断を戻す条件**　現状の照会で解ける差分計算は技術比較で進める。履歴保持や過去の根拠を見せる範囲を変更する必要がある場合だけ、権限と保持方針を確認する。

[統合設計と8製品の分担](../README.md) に従う。単体の研究はTokiGraph側、Suisuiの受入条件はこのリポジトリで管理する。

## 開発目標と研究案

以下は将来の拡張や比較実験を含む。現行の動作は冒頭の契約と適合例を参照する。

**「いつ有効だったか」「その時点までに何が分かっていたか」を、関係の経路と出典付きで返す埋め込み索引。** 独立利用例は、見積もり時点の契約条件を後から訂正した履歴の追跡。ローカルファイルから索引を作り、過去の回答を再構成できるCLIと読取ライブラリを用意する。

[二つの時間軸を持つ履歴](https://martinfowler.com/articles/bitemporal-history.html)、[Zep](https://arxiv.org/abs/2501.13956)、[PROV-DM](https://www.w3.org/TR/prov-dm/) を基に、事実が成立した期間とシステムがその情報を保有した期間を分ける。質問パターンの決まった探索は [SQLite](https://www.sqlite.org/lang_with.html) から始める。全体傾向の要約は [GraphRAG](https://arxiv.org/abs/2404.16130) の別課題とし、個別の未着判定に使わない。

## データと探索

- **索引の内容**　各辺に範囲、主体ID、関係型、対象ID、`validFrom/validTo`、`knownFrom/knownTo`、出典IDと版、根拠参照を持つ。期間は開始を含み終了を含まない。終了の省略は継続中。並び順が必要な場合は記録時刻と原本連番を組にする。
- **更新**　`apply(batchRef, baseRevision, nextRevision)` で、許可された出典の確定済み変更・撤回だけを取り込む。同じ版と同じ内容は変更0件。同版の衝突・連番の欠落は公表せず `stale`。訂正前の記録を閉じて新版を加え、索引と利用可能な版を一緒に確定する。失敗時は直前の確定版を保持する。
- **探索**　スコープ・関係型・始点と逆向きの索引を計測する。既知の短い経路は結合で処理し、可変長だけ再帰を試す。辺ごとに現在の閲覧権限、二つの時間条件、経路内の重複を検査する。深さ・訪問辺・返却数を別々に制限する。
- **撤回と消去**　過去の業務上の訂正は許可された履歴照会の対象。現在の閲覧権剥奪・原本の消去は過去時点への問い合わせにも適用する。索引更新が追いつくまで該当部分を閉じ、キャッシュ・件数・候補名からも漏らさない。

## 将来の入出力案

`query` は登録済みの `pattern`、起点、二時点、求める原本版と上限を受ける。任意のSQLは受け付けない。例では14:58受信の情報を15:04に記録した。日本時間15:00の出来事を、15:05までの知識で照会する。

```json
{
  "input": {
    "pattern":"request_documents","startId":"req-9","sourceRevision":"s42",
    "validAt":"2026-12-23T06:00:00Z","knownAt":"2026-12-23T06:05:00Z",
    "maxDepth":3,"maxEdges":500,"limit":10
  },
  "output": {
    "sourceRevision":"s42","coverage":"complete",
    "bindings":[{"targetId":"pdf-8","edgeIds":["e2","e9"],"evidenceRefs":["req-9/r5/thread-4","thread-4/r5/msg8"]}]
  }
}
```

`knownAt` を15:00に戻せばこの経路は見えない。`complete` は指定範囲の原本観測と索引追随、探索完了の三つが揃う場合だけ。上限到達は `partial`、観測範囲を確認不能なら `unknown` とし、両方で `reason` を必須にする。索引自体が読めないときは `unavailable`、権限不足は `denied`。空の `bindings` から外部全体の不在は推定しない。初期上限は深さ4、訪問1万辺、返却100件。超過要求は `limit` エラー。

## 最初の性能実験

索引なし、始点からの索引だけ、逆方向も含む索引の順で一要素ずつ増やす。出典の解決と権限の再検査を含む時間、索引1辺当たりの追加バイト、取り込み時の書き込み量を同時に測る。よく参照される人物への偏りが強い場合は、起点と対象資料のうち候補の少ない側から探索し、同じ許可経路を返すか照合する。

## 性能の仮説と検証

| 観点 | 比較と初期目標 |
| --- | --- |
| 正確さ | 小さなグラフを [NetworkX](https://networkx.org/documentation/stable/reference/algorithms/generated/networkx.algorithms.simple_paths.all_simple_paths.html) と独立に列挙し、二時点の正解表に照合。訂正、権限剥奪、循環、撤回で許可された経路と根拠が全件一致。誤った `complete` と範囲外返却0件 |
| 検索 | 10万件の約束、100万辺。通常分布と一人に関係が集中する分布を分離。固定1〜3段、先頭20件、定常時p95を通常50ms・集中200ms以内とする。上限で打ち切った割合を併記 |
| 更新と容量 | 1,000辺の訂正、1%の撤回、全再構築で索引サイズ、最大RSS、確定時間を計測。1%の差分反映時間を再構築の10%以下にし、結果集合は同一 |
| 代替実装 | 単純な結合、再帰CTE、[Oxigraph](https://github.com/oxigraph/oxigraph) を同条件で比較。二時点と権限の変換費用を含める。[Graphiti](https://github.com/getzep/graphiti) の抽出費用は探索のベンチマークから分ける |

[Suisuiの一般質問検索](https://github.com/albert-einshutoin/Suisui/blob/1f0d6f8ce79211064861bae2649fecd482508f12/Sources/SuisuiCore/Knowledge/WorkspaceQuestionRetriever.swift#L91-L105) は検索失敗時にも会話を続ける。未着判定には観測範囲付きの別の読取口を使う。語彙は [Ontology](../ontology/design.md) の確定版から変換可能にし、原本はホスト、断片の照合は必要時だけ Memory Pager・QZT 側が担う。
