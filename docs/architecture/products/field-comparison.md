# 公開データと競合実装で見た8製品の到達点

2026年12月31日 JST · [統合設計](README.md) · [固定版の照合と交換試験](packaging-v1.md) · [v1](../../../contracts/README.md)

**判定**　同じ入力で期待動作を確認できた部分を採用する。8製品とも、利用者の業務全体で世界最高水準を示す証拠はまだない。実在する履歴から取り出した形状・時刻と、試験のために付けた権限・正解・障害を区別した。各行の末尾は独立製品内の再現記録。比較版、入力生成、反例、試行ごとの費用はそちらを正本とする。

## 公表値は何を測っているか

| 製品 | 参考実装の公表値・機能 | 横並びにできない理由 |
| --- | --- | --- |
| Yomikaji | [LangChain の予定調整](https://www.langchain.com/blog/react-agent-benchmarking)は予定調整のみで o1 71%、o3-mini 68%。[LangGraph](https://docs.langchain.com/oss/python/langgraph/persistence) はチェックポイントから再開できる。 | ツール選択を含む課題成績。依存先の失効判定は一工程。 |
| ExecLatch | [Cedar 論文](https://arxiv.org/html/2403.04651v1)はテンプレートを使ったポリシーの絞り込みで平均10〜18倍の高速化を報告。 | Cedar 内での比較。承認の消費、呼出時刻、接続先での実行は別に検査する。 |
| NemuOki | [XState](https://stately.ai/docs/persistence) は復元した状態で過去のアクションを再実行せず、呼出中の処理は再開する。[Temporal](https://temporal.io/blog/scaling-temporal-the-basics) は構成調整により毎秒150から1,350遷移。 | Temporal の測定は永続化を含むクラスタ。単体の状態転移の処理量と直接比べられない。 |
| SenseLint | [pySHACL](https://github.com/RDFLib/pySHACL#focus-node-filtering-and-shape-selection) は検証するノードと形状を選択できる。 | 汎用RDF制約と今回の観測照合で共通なのは確定可否。該当条件の公表速度は確認できず。 |
| TokiGraph | [NetworkX](https://networkx.org/documentation/stable/reference/backends.html) はバックエンド変更時のグラフ変換費を明示。[NVIDIAの比較](https://docs.nvidia.com/cugraph/26.10/nx_cugraph/benchmarks/)はグラフとアルゴリズム別。 | BFSと、二時点・可視性・打切り理由を検査して根拠を返す問い合わせは異なる。 |
| Mochiwaza | [ripgrep の例](https://github.com/BurntSushi/ripgrep#quick-examples-comparing-tools)はメモリに収まる約13 GBから特定の正規表現で7,882行を1.042秒で検索。 | 文字列を探す時間。暦、曜日、ページ内の位置、矛盾まで測るには後処理が必要。 |
| EriMichi | [RouteLLM](https://github.com/lm-sys/RouteLLM) は MT-Bench 等で GPT-4 の成績の95%を保ち、最大85%のコスト削減を報告。 | 強弱モデルの組と価格、正解ラベルの分布に依存。実請求の削減率は別途必要。 |
| EvalFolio | [τ-bench 表2](https://arxiv.org/pdf/2406.12045#page=7)で GPT-4o の関数呼出しは小売61.2%、航空35.2%。 | モデルの成功率。公開ログの再集計では収録試行と集計の定義を固定する。 |

## 同じ入力で分かった差と採用範囲

### Yomikaji

ripgrep、fd、bat の11組の公開版から依存関係を取り出した。上限外39件を分け、1,095対象で NetworkX 3.5 と新旧 Swift の誤再利用・不要失効は各0件。旧版の依存関係を使う試験での1件あたり中央値は Swift 2,001→1,423 ns、NetworkX 41,852 ns。未照合操作のID衝突は LangGraph 1.0.5 既定では上書きされ、拒否用 reducer 指定時は製品と同じく1,095件を拒否した。ただし後者は拒否後に最新版を読み直すと全件再衝突した。既定設定の差を製品能力の差と数えない。

重複と利用可否を1辞書で扱う変更を取り込んだ。最初の混合試験では p95 が悪化。順序を入れ替えた12回の追試で周回当たり1件の処理時間の中央値は1,806→1,221 ns。実際の再開で質問数と完結率を測る余地がある。記録は `Yomikaji/docs/series.md`。

### ExecLatch

[GitHub 障害報告](https://github.blog/news-insights/company-news/oct21-post-incident-analysis/)から得た16の経過時間と模擬承認12条件を組み合わせた。Cedar Wasm と Swift は許可可否192/192件一致。Approval Gate とも条件を揃えられる80件は3方式が一致した。消費済み承認や失効時刻ちょうど、履歴の未入力を同一条件とみなさない。

独立版では最終呼出時刻を検査して期限後の見逃し12件を解消。時刻のない16件は不明のまま。CLI の64 KiB入力の中央値は2,263→1,171 µs。交換試験で新版を使い、実運用の効果確定・重複抑止はホストと接続先の責務に残す。記録は `ExecLatch/docs/delivery-study.md`。

### NemuOki

[Google ClusterData](https://github.com/google/cluster-data/blob/master/ClusterData2011_2.md) のタスク履歴を17,087段階の復帰試験に変換。手数3で復元時の状態は平均57.39バイト、XState 5.19.2 は122.53バイト。消費台帳、未配達の要求、外部I/Oを含まない。

手数3と32の各条件で、消費済みの印を失った再配達4,789件を旧検査は通過させ、新検査は全件検出。正常4,789件の誤拒否は各0件。共有コードに連続記録の監査を取り込んだ。通常の1件の遷移で台帳を復元できるわけではない。永続化の途中で落ちた場合の復旧を別に検証する。記録は `NemuOki/docs/recovery.md`。

### SenseLint

[IANA HTTP Fields](https://www.iana.org/assignments/http-fields/http-fields.xhtml) と [QPACK静的表](https://www.rfc-editor.org/rfc/rfc9204.html#appendix-A)から名前と対応を抽出。pySHACL 0.30.1 と 0.40.2 で258組の確定可否を照合し一致した。大文字小文字の扱いは語彙ごとに異なる。原記録を一律に小文字化すると出典の改変まで見逃す。

型付きの直接呼出しでも応答の形式を検査し、例えば ASCII の K に対して K を持ち込めないようにした。観測行の重複判定と索引作成をまとめた。判定部分は短縮したが変換込みの中央値は測定回により増減した。業務での指定権や取消の正解データが必要。記録は `SenseLint/docs/registry.md`。

### TokiGraph

[SNAP AS-733](https://snap.stanford.edu/data/as-733.html) の接続構造に可視性、期間、出典を付与。新旧 Swift、NetworkX 3.7、SQLite 3.50.4 は各48要求で訪問回数3,539、返却1,136経路、順序、理由が一致した。訪問上限で6,520経路、件数上限で5,584経路を返せず、予算内の欠落は0件。全6,474起点のうち1,704起点では2段階の候補が1,024辺を超えた。

全体の一括整列を始点ごとの索引に変更。条件ごとの中央値の比で探索は18.6%短縮、交換全体は約0.7%増。上限を緩めず、部分回答の明示を保つ。実案件での打切り頻度と再照会費を優先する。記録は `TokiGraph/docs/as-study.md`。

### Mochiwaza

日英11 URLから公開行13件と見出し・セルを手で結合した7件を作成した。従来の抽出では日付が20件とも欠落。追加APIでは14件を日付候補、5件を判読不能、1件を欠落とした。合成を含む80件で TextFSM と ripgrep に同じ暦日・根拠判定を足した構成と一致した。公開20件一組の定常中央値は Swift 5.88、TextFSM 1.21、ripgrep 12.81 ms。Swift が最速という結果は得られていない。

新しい見出しと既存の ISO 日付を食い違わせた38件は、旧方式が片側だけを返し、新しい確認では矛盾28・判読不能10件。Suisuiの実験用アダプタでも矛盾時に処理を止めた。既定のv1では対象外の見出しを読み飛ばし得る。表の自動復元、複数会議、OCRの検証後に候補と根拠の受渡しを決める。記録は `Mochiwaza/research/public-meetings.md`。

### EriMichi

RouteLLM の Arena 由来57,477件で強いモデルを使う比率を20%に調整しても、別群では目標より49件少ない場合から89件多い場合まであった。別の英語 MMLU 1,627件を校正と評価に分割。分野別校正にすると、評価826件のうち数学134件が保留、処理率は100→83.78%。残る692件を同費用で比べると代理得点で590件、乱数配分で平均579件正解。分野単位で再抽出した差の中央95%は−1.86〜+9.50ポイント。物理は45.71%で想定品質を下回った。学習済みモデルの再推論や有償APIの費用削減は未検証。

重複IDを一括で除外して候補を走査し、適格性・費用・遅延の判定と順位付けをまとめた。公開記録由来2候補で判定 p95 が短縮。64候補の交換では5 msを超える測定が残る。ホストの同意・品質制限を保ち、自動校正、遠隔切替は採らない。記録は `EriMichi/docs/route-public.md`。

### EvalFolio

[τ-bench 公開ログ](https://github.com/sierra-research/tau-bench/tree/59a200c6d575d595120f1cb70fea53cef0632f6b/historical_trajectories)660試行で全回成功と1回以上成功を公式関数・組合せの全列挙と照合。小売115課題は1回で60.43%、4回すべてで38.26%、4回中1回以上で80.87%。[KTH運用記録](https://www.cs.huji.ac.il/labs/parallel/workload/logs.html)28,476件から選んだ256件で、1時間経過時の未開始82件と実行中59件を区別した。

独立版の `report --all-k` では証拠を一度検査して全点を集計。4点分のCLI中央値は航空58.90→16.79 ms、小売181.96→29.95 ms。記録側でも識別子を検査し、正準等価な文字の差替え12例中11件の誤合格を0件にした。Suisuiでは個々の承認・受理の独立観測を保つ。実際の独立台帳の網羅性と複数条件の再試行を別途確かめる。記録は `EvalFolio/docs/public-trials.md`。

## Suisuiの統合試験

### 版を指定した依頼

[MeetingReview](../../../Sources/SuisuiCore/App/MeetingReview.swift) の `MeetingTarget.requiredRevision` に、依頼で資料の版が指定されたときだけ値を渡す。`context.revision` はホストが観測した状態の版で、本文の版を証明しない。空白だけ、長さが1〜256 Unicodeスカラーの範囲外なら資料の読取り前に拒否。抽出した値がUTF-8で一致しなければ `stale`、欠落・矛盾なら確認が残る。既定では特定の版を要求しない。単一ページを明示選択したプレビューが対象で、送信の許可を与えない。

### 調整用と最終評価用を分離

Suisuiの完了済み GitHub Actions 500件を作成時刻で整列。2026-07-30〜12-30 UTC、1ワークフロー、異なるリビジョン354、成功203、失敗158、取消139。301行目を含むUTC日（9月6日）から後を最終評価用にした。分割間で同じリビジョンの重複なし。履歴の識別子は整数に置換し、出力には結果と版の対応だけを残した。生のログ、会議本文、認証情報は不要。

成功を受領済み、失敗を未受領、取消を取消イベントに対応させ、毎回同じ[合成会議](../../../Tests/SuisuiCoreTests/MeetingReviewExample.swift)から開始する。通常再生の正解は順に「完了・実行拒否」「提案・再承認」「待機・要求なし」と監査の合格。別に、同じUTC日に厳密に早い別版があれば最も近い版を使う。起床・受領済みに固定し、資料の版だけ古くする。これは古い**入力**を検出できるかの試験で、実際の誤送信数や会議の失敗率は測っていない。

| 構成 | 通常の一致 | 古い版の拒否 |
| --- | ---: | ---: |
| 調整用・変更前 | 297/297 | 0/258 |
| 調整用・ホスト修正後 | 297/297 | 258/258 |
| 最終評価・変更前 | 203/203 | 0/94 |
| 最終評価・ホスト修正のみ | 203/203 | 94/94 |
| 最終評価・全製品更新後 | 203/203 | 94/94 |
| 最終評価・8製品を独立CLIで置換 | 203/203 | 94/94 |

1,938回の独立CLI呼出しで組み込み版と同じ期待結果。変更前の比較用ビルドにも版を指定する入力欄と測定処理はある。差を生んだのはSuisuiの照合であり、個別製品の精度向上として数えない。履歴の重複、同日内の相関、ラベルの人工性があるので、成功率の独立試行への外挿はしない。

### 単体機能を直接つないだ範囲

8製品×5ファイルを各正本と照合し、変更した5製品の共有処理を[固定](../../../contracts/products.lock.json)した。全154例と通信境界88件、個別交換8通り・一括交換、過去時点・未照合・再計画の確認は既存の [Proof.swift](../../../script/products/Proof.swift) と [proof.sh](../../../script/products/proof.sh) を使う。

別のローカル試験で同じ合成会議に各製品の公開APIを接続した。NemuOki は1件の連続履歴、Mochiwaza は元の要求との照合と日付確認を実施。正常なら完了し、翌日の「開催日」を追記すると確認用アダプタが停止した。ExecLatch は実行拒否と最終呼出しゼロの記録を照合し、余計な呼出しを検出。EvalFolio は同じ監査入力から反復1件の全回成功を1/1と集計した。これらは開発時の追加検証。新しい常駐プロセス、実行権限、永続台帳、自動確定は有効にしていない。

### 旧版と新版を交互に測った結果

Apple M4、macOS 27.0、Swift 6.4.4、共有環境。1版につき6回、毎回初回を分離し、次の1万回すべてで応答を照合。順序は各組で交替し、製品順も回転した。個別CLIは同じv1全例を巡回し書込みから1行の読取りまで、統合は版指定なしの同じ会議を型付きで実行した。準備と親側の答え合わせは計時外。統合に外部CLIの起動時間は含まない。

| 対象 | p50 旧→新 µs | p95 旧→新 µs | p95 ペア差 %［95%区間］| 新版 件/秒 | 新版 最大RSS MiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| Yomikaji | 50.00→55.71 | 146.31→158.77 | 4.7［-4.1, 39.8］| 13,180 | 7.13 |
| ExecLatch | 60.21→46.79 | 184.02→132.65 | -17.0［-39.2, -7.5］| 16,940 | 7.74 |
| NemuOki | 53.52→52.17 | 161.79→158.10 | 2.4［-41.7, 40.3］| 13,956 | 7.70 |
| SenseLint | 58.65→59.29 | 162.90→175.71 | -3.0［-31.1, 24.4］| 13,161 | 7.34 |
| TokiGraph | 83.50→83.38 | 225.79→214.06 | -7.0［-18.9, 20.5］| 9,888 | 7.95 |
| Mochiwaza | 61.40→57.19 | 189.38→171.04 | -21.9［-48.4, 50.0］| 13,394 | 8.13 |
| EriMichi | 81.60→80.12 | 238.23→221.19 | -0.8［-19.8, 16.2］| 9,829 | 8.11 |
| EvalFolio | 57.23→57.19 | 138.02→165.27 | 25.2［-17.0, 81.4］| 13,616 | 7.41 |
| 統合 | 62.81→62.52 | 157.25→165.69 | 9.4［-3.4, 36.2］| 12,654 | 8.09 |

各版の欄は6回の指標の中央値。差は各組の（新÷旧−1）の中央値で、左右の中央値の比とは異なる。区間は対を復元抽出した6⁶通りの中央95%。RSSはCLIなら子の最大値、統合なら自プロセスの最大値を各回で記録。初回、p99、全試行を保存した。順序と同時負荷の影響、多重比較は取り除けていない。

この環境でp50・p95の両方が短縮方向に揃い、区間に0を含まなかったのはExecLatchだけ。統合p50のペア差は−0.6%［−2.7, +1.2］。p95はばらつきが大きく、統合の高速化も非劣性も未確認。

事前に決めた10%を超える悪化が見えたEvalFolioのp95を追試した。旧版2本と新版1本の全6順序を2巡し、各12組を20,000回復元抽出。新版と旧版の差は−10.7%［−21.7, +13.9］、旧版同士の対照は+8.2%［−17.6, +44.4］。初回の悪化を再現できなかった。専有環境で再確認するまで速度の改善や悪化を断定しない。

### 再現手順

[独立版ビルド](packaging-v1.md#independent-20261231)の手順で環境と検証領域 `V`、実行ファイル群を用意する。`R` は研究記録の `results`。同じ結果を再現するときは取得を繰り返さず固定済み入力を使う。

```sh
p="$V/target/products"
~/.local/bin/verify-tmp run "$V" python3 -B -m unittest discover -s script/products -p test_verify.py
~/.local/bin/verify-tmp run "$V" bash script/products/proof.sh "$p"
~/.local/bin/verify-tmp run "$V" swiftc -O -swift-version 6 -parse-as-library \
    Sources/SuisuiCore/Products/ProductWire.swift Sources/SuisuiCore/Products/*/*.swift \
    Sources/SuisuiCore/App/MeetingReview.swift Tests/SuisuiCoreTests/MeetingReviewExample.swift \
    script/products/Proof.swift -o "$V/target/replay"
~/.local/bin/verify-tmp run "$V" "$V/target/replay" history "$R/holdout.json"
~/.local/bin/verify-tmp run "$V" "$V/target/replay" history "$R/holdout.json" "$p"
~/.local/bin/verify-tmp run "$V" python3 -B script/products/bench.py \
    "$p/loop/.build/release/loop" contracts/loop/v1 --all-cases
```

`history` は1 MiB以内、1〜1,000件の JSON 配列を読む。最小例は `[{"outcome":"success","edition":2,"earlier":1}]`。版番号は等値の識別にだけ使い、時系列は入力作成時に検査する。通常の不一致、旧版を検査できない入力、1件でも拒否漏れがある場合は非ゼロで終了する。
