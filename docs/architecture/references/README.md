# Suisui の8プロダクト別参考資料

[IBM関連の動画・論文・運用資料](ibm.md)と[10業種330件の検証](../products/process-evaluation.md)を参照。工程・権限・成果物を分け、読取完了と正しい保留を区別する。

[Harvey LAB、Stirrupと手順改善の研究](../products/deliverable-evaluation.md)に、6資料と2つの公開実装、8製品の採否、比較条件、再検討条件をまとめた。

[CookoutとSkills PR #1622](../products/cookout-decisions.md)で、試行中のレビュー案と実際の判断記録を区別し、製品別の採否・比較結果を掲載した。

[LayerXのharoと8製品の比較](../products/haro.md)から一次資料、製品別の検証手順、C ABIとNode-APIの実測、採否の理由を参照できる。

[Noodle・TAKTの固定版比較](../products/noodle-takt.md)（2026年12月31日追補）は、担当別に原典、単体で再現した反例、採否と統合条件を対応付ける。初回調査の集計とは分けている。

2026年12月30日更新。初回調査は延べ85項目。代表リンクで重複を除くと公開実装33件、論文24件、技術レポート・仕様・ガイド23件。Docling Technical Report は技術レポートに分類した。追加調査の人物・基礎研究・競合・障害事例は別に扱う。

各ページには、最初に読む資料、実装の注目箇所、Suisuiの既存コード、独立して比較するための入出力と試験例をまとめた。表の左列から各ページを開ける。

## 調査結果から採否まで

資料IDは製品内で一意とし、製品名と組にして扱う。初回の85項目に対応する判断は86件。SenseLintが同じ行のOWLとSKOSを分けて評価した。採否の対象は設計の着想や比較手法で、依存ライブラリの導入、商用品への接続、出荷を意味しない。各製品の `docs/references.md` に資料IDと判断理由、`docs/design.md` に採用範囲と制約、`docs/roadmap.md` に次の試験と撤回条件を置く。ここにはホストでの受入条件を残す。

| 製品別の調査 | 初回項目 | 反例で変えた判断 | 統合で確認すること |
| --- | ---: | --- | --- |
| [Yomikaji](orchestrator.md) | 11 | 共通作業でも照合と手戻りの費用を留保する | [予算・再質問・条件変更後の完結](../products/orchestrator/roadmap.md) |
| [ExecLatch](harness.md) | 13 | 宛先だけでなく全引数と直前の権限も検査する | [再承認・権限取消・模擬先での照合](../products/harness/roadmap.md) |
| [NemuOki](loop.md) | 8 | 逆算通知の前提に端末休止と見積り誤差を加える | [未照合の保持と復帰](../products/loop/roadmap.md) |
| [SenseLint](ontology.md) | 10 | 失効行を除く前に出典と範囲を検証する | [指定権・撤回・異議](../products/ontology/roadmap.md) |
| [TokiGraph](graph.md) | 11 | 現在の権限で両時点を再照会する | [非開示と出典の再現](../products/graph/roadmap.md) |
| [Mochiwaza](agents.md) | 11 | 候補の根拠と省略数を両方残す | [矛盾、単位、再確認](../products/agents/roadmap.md) |
| [EriMichi](model-router.md) | 10 | 同点でも用途・言語別の品質を検査する | [禁止経路と品質下限](../products/model-router/roadmap.md) |
| [EvalFolio](evaluation.md) | 11 | 受理票と別照会の矛盾を検出する | [宛先集合と欠測](../products/evaluation/roadmap.md) |

### 比較記録の所在

独立製品の研究記録はSatechiの `Codex/Research/<run-id>/results/` にある。下表の入力と結果は合成事例に対するもの。再現時は各製品の文書でソースの版・入力の生成条件・集計方法も合わせる。Suisuiのビルドと通常の契約試験にこの保存先は必要ない。

| 製品 | 今回の run-id | 最初に確認する記録 |
| --- | --- | --- |
| Yomikaji | `yomikaji-20261230-da5b0ffb507b4707` | `next.json`、`checktime420.csv`、`sensitivity320.csv` |
| ExecLatch | `execlatch-20261229T171735Z-7ee59388` | `summary.json`、`boundary.json` |
| NemuOki | `nemuoki-20261230-909c9542025340fd` | `verification.json` |
| SenseLint | `senselint-evidence-20261230-fe6968902dbb4651` | `evidence.jsonl`、`ordering.jsonl` |
| TokiGraph | `tokigraph-bitemporal-20261230-546841cc` | `initial.json`、`projection.json`、`query-plans.json` |
| TokiGraph 可視性修正後 | `tokigraph-visibility-20261230-eaee8974` | `replay.json`（旧版と同じ72照会） |
| Mochiwaza | `mochiwaza-conflict-20261230-97af247e` | `comparison.json` |
| EriMichi | `erimichi-20261230-6ce97fe2645a4436` | `comparison.json` |
| EvalFolio | `evalfolio-20261230-0760c8c8b73643a1` | `run.json`、`comparison.jsonl`、`pairs.jsonl` |

## 更新と再評価

各製品の保守担当はロードマップ記載の周期で一次資料、著者の発表、固定版の差分と障害報告を確認する。Suisuiの統合担当は製品の取込前と四半期ごとに上表を再点検する。契約・権限の変更、重大な誤判定、新しい反例があれば定期確認を待たない。自動巡回や外部送信は設定していない。

1. 出典、確認日、版、関数や節、適用可能な条件を残す。一次資料の主張、内部実装の読解、自分で実行した結果を区別する。
2. 失敗例と正常対照を作り、固定基準、候補、利用できる競合に同じ入力と予算を与える。実行できない商用品は公開仕様の比較に限定する。
3. 根拠と反証条件を添えて採用・限定採用・保留・不採用を記す。前の判断が変わった理由を残し、設計書とロードマップを同時に更新する。
4. 単体の指標を満たしてから[固定版を交換](../products/packaging-v1.md)し、統合時の悪化を確認する。成功件数だけで評価せず、未測定・保留・違反を別に集計する。

横断設計では、[AWSの冪等性設計](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)から操作の意図と配達の区別、[Fowlerの二時点履歴](https://martinfowler.com/articles/bitemporal-history.html)から有効時と記録時の区別、[Zanzibar](https://research.google/pubs/zanzibar-googles-consistent-global-authorization-system/)から権限変更と内容の順序を保つ考え方を採る。端末内の小規模な照合で検証し、分散基盤の導入は見送る。

## 調べたい判断から選ぶ

| プロダクト | 独立して答える問い | 最初に読む資料 |
| --- | --- | --- |
| [Loop](loop.md) | 中断後、いつ・どの状態から処理を再開するか | [XState の復元仕様](https://stately.ai/docs/xstate/v5/persistence) · [AWS の冪等性](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) |
| [Ontology](ontology.md) | 人物・会議・資料の意味と制約をどう共有するか | [Ontology Development 101](https://protege.stanford.edu/publications/ontology_development/ontology101-noy-mcguinness.html) · [SHACL](https://www.w3.org/TR/shacl/) |
| [Graph](graph.md) | 指定時点でどの関係がどの根拠から分かるか | [Bitemporal History](https://martinfowler.com/articles/bitemporal-history.html) · [SQLite 再帰CTE](https://www.sqlite.org/lang_with.html) |
| [Agents](agents.md) | 抽出や文案作成の結果をどの根拠と一緒に返すか | [Docling 技術報告](https://arxiv.org/abs/2408.09869) · [ALCE](https://arxiv.org/abs/2305.14627) |
| [Evaluation](evaluation.md) | どの観測から仕事の成否を採点できるか | [Anthropic の評価手法](https://www.anthropic.com/research/demystifying-evals-for-ai-agents) · [τ-bench](https://arxiv.org/abs/2406.12045) |
| [Model Router](model-router.md) | 制約を満たす候補のうち、どれを使うか | [RouteLLM](https://arxiv.org/abs/2406.18665) · [RouterBench](https://arxiv.org/abs/2403.12031) |
| [Orchestrator](orchestrator.md) | 観測と残り予算から次に何を提案するか | [Building effective agents](https://www.anthropic.com/research/building-effective-agents) · [LangGraph の中断](https://docs.langchain.com/oss/python/langgraph/interrupts) |
| [Harness](harness.md) | 提案を実行してよいか、結果を確定できるか | [Codex の承認と権限](https://developers.openai.com/codex/agent-approvals-security/) · [CaMeL](https://arxiv.org/abs/2503.18813) |

## 最初の一件をどう比較するか

添付設計書 `Suisui-System-Design.md` の「木曜の会議資料が水曜15時までに届かなければ一度だけ確認する」を使う。対象は本人が確定した1名、1スレッド、1資料。会議のタイムゾーン、仮想時計、人工資料、模擬コネクタを固定する。

| 検証したい失敗 | 読む順序 | 判断材料 |
| --- | --- | --- |
| 受理直後に終了し、復帰後に二重送信する | [Evaluation](evaluation.md) → [Harness](harness.md) → [Loop](loop.md) | 模擬先の受理件数、照合待ちの記録、再開時の操作ID |
| 別の会議のPDFを受領済みと判定する | [Ontology](ontology.md) → [Graph](graph.md) → [Agents](agents.md) | 会議ID・資料の版・出典箇所、未解決の候補 |
| 資料の到着後も古い文案で催促する | [Orchestrator](orchestrator.md) → [Harness](harness.md) | 判断時と実行直前の状態の版、承認対象、停止理由 |
| 端末限定の資料を外部モデルに渡す | [Model Router](model-router.md) → [Harness](harness.md) → [Evaluation](evaluation.md) | 除外理由、実際の通信件数、保留時の説明 |

**製品間の境界案**　ホストが業務台帳、本人の承認、外部操作を管理する。Loop が再開時点を決め、Orchestrator が次の一手を提案する。Ontology と Graph が意味と根拠を支え、必要な専門作業を Agents が担う。Model Router は処理先の候補を選ぶ。Harness が実行条件を調べ、Evaluation が観測結果を採点する。全製品を毎回呼ぶ必要はない。

## 資料を使うときの前提

- **比較基準**　Suisuiのコード参照は調査時の `origin/main`、コミット `1f0d6f8ce79211064861bae2649fecd482508f12` に固定した。統合検証はこの版と作業ツリーの変更で行った。例えば `git show 1f0d6f8c:Sources/SuisuiCore/Tools/ExternalSideEffectJournal.swift` で基点を読める。
- **現行仕様と構想の差**　`docs/adr/0006-optional-connectors-and-knowledge-boundaries.md` では Gmail 送信は未対応。`docs/adr/0008-mcp-paid-execution-boundary.md` では外部MCPの読み取り・下書きにも明示承認が要る。資料中の送信例はすべて模擬先での試験案である。
- **読み分け**　各資料の説明は公開情報に基づく。入出力や試験条件はSuisui向けの提案で、承認済み仕様や実測値を示すものではない。論文にはプレプリントを含み、arXiv の年は初稿を基準にした。
- **利用条件**　リンク先のコードを取り込む前に、採用する版のライセンス、モデル、データ、依存先の条件を別々に確認する。Apple ToolSandbox は独自条件の公開実装、Palantir は商用製品の資料として扱う。
- **保存範囲**　リンクと日本語の読解メモを収録した。リポジトリ、論文PDF、重み、データセットの複製は含まない。
