# Evaluation｜成果と失敗を再現して比較する

[資料一覧](README.md) · [Harness](harness.md) · [Loop](loop.md) · [Model Router](model-router.md)

## EvalFolioで採る着想と検証

Shunyu Yaoらのτ-benchによる最終状態の評価に、禁止された途中状態の検査を組み合わせる。[LangSmith](https://docs.langchain.com/langsmith/evaluation-concepts) を参考に事前課題と運用中の観測を分ける。追跡ログの存在だけでは正解を証明できない。

**統合判断**　次版では宛先付き受理票と受理時点の外部確定記録を同じ条件で扱う。操作・試行・発行元・版・宛先集合の対応を検査し、両方あれば矛盾も調べる。証明した違反は `fail`、証拠不足は `unknown` とする。 [設計と実測の範囲](../products/evaluation/design.md) · [次の比較と撤回条件](../products/evaluation/roadmap.md)

**資料のたどり方**　初回の11項目に独立リポジトリの資料ID（O1–O5、P1–P4、R1–R2）を付した。`EvalFolio/docs/references.md` で、各IDから固定版・採否・限界・実験方法を確認できる。比較記録は E1–E3。以下の試験案には今回の比較で見送った方式も含む。

## 当初の比較課題

**最初の問い**　「確認しました」という自然な返答に、実際には二度送ったケース、必要なときに何もしなかったケース、受領済みなので正しく止めたケースが混じっていないか。

最初に Anthropic の評価記事と τ-bench を読む。模擬先の最終状態、途中で一度でも起きた違反、ユーザーへの説明を個別に採点する。

## OSSと公開実装

| 実装 | 読みどころ | Suisuiでの使い方 |
| --- | --- | --- |
| `O1` [Inspect AI](https://github.com/UKGovernmentBEIS/inspect_ai) · MIT | [Tasks](https://inspect.aisi.org.uk/tasks.html) の dataset、solver、scorer。 | シナリオ、比較対象、採点器を独立させ、一つずつ交換する。 |
| `O2` [τ²-Bench](https://github.com/sierra-research/tau2-bench) · MIT | ユーザーとエージェントの双方が環境を変更できる課題。 | 承認待ちの途中で本人が資料を追加したり、会議を延期したりする入力列を作る。 |
| `O3` [Harbor](https://github.com/harbor-framework/harbor) · Apache-2.0 | [Task format](https://docs.harborframework.com/tasks/overview) の指示、環境、検証器。 | 提案側から正解や採点器を書き換えられない構成を参考にする。端末での小さな試験は固定データで始める。 |
| `O4` [AgentLab](https://github.com/ServiceNow/AgentLab) · [Apache-2.0](https://github.com/ServiceNow/AgentLab/blob/main/LICENSE) | Webエージェントの実験管理と再現性。 | 複数条件の試行、環境情報、失敗例をまとめる方式。Web操作の成績をmacOSへ外挿しない。 |
| `O5` [Apple ToolSandbox](https://github.com/apple-aiml-research/ToolSandbox) · [独自ライセンス](https://github.com/apple-aiml-research/ToolSandbox/blob/main/LICENSE) | 状態のあるツールと途中到達点の評価。 | 「承認前に送って後で取り消す」ような最終状態だけでは検出しにくい違反を採点する。公開コードの利用条件は個別に確認する。 |

## 論文

- `P1` [τ-bench](https://arxiv.org/abs/2406.12045)（2024） — 目標と最終DB状態の照合、複数試行の一貫性を測る `pass^k`。同じ課題で k 回すべて成功する信頼性を重視する。少なくとも一度成功する `pass@k` も併記するなら名称を分ける。
- `P2` [τ²-Bench](https://arxiv.org/abs/2506.07982)（2025） — 共有環境でユーザーの行動と協調する評価。本人の操作で前提が変わった後に古い提案を捨てられるか試す。
- `P3` [ToolSandbox](https://arxiv.org/abs/2408.04682)（2024） — 中間・最終到達点と状態依存を評価する。正しい別手順を許しつつ、承認前の実行を禁じる採点に向く。
- `P4` [Measuring AI Ability to Complete Long Software Tasks](https://arxiv.org/abs/2503.14499)（2025） — 人間の作業時間と成功率を結びつける手法。秘書業務では人が手を動かした時間、モデルの処理時間、資料待ちの経過時間を区別する。

## 技術レポート

- `R1` [Anthropic — Demystifying evals for AI agents](https://www.anthropic.com/research/demystifying-evals-for-ai-agents) — タスク、試行、採点、実行記録、環境に残った結果を整理する。送信回数は機械判定、文案の自然さは人の判定など、評価対象に応じて使い分ける。
- `R2` [METR — Measuring AI Ability to Complete Long Software Tasks](https://metr.org/blog/2025-03-19-measuring-ai-ability-to-complete-long-tasks/) — 上記研究の解説と測定条件。課題の難度や対象分野が異なる数値を直接比較しない。

## Suisuiでの比較案

**既存の足場**（`1f0d6f8c`）　`Sources/SuisuiCore/App/SuisuiHarness.swift:3–19` の既存シナリオ分類を再利用する。`Sources/SuisuiCore/Knowledge/KnowledgeAdvanced.swift:951–980` には検索モード別の先頭一致と遅延の測定例がある。検索精度は業務完了率とは別に記録する。

**単体の境界案**　`grade(caseVersion, expected, trace, observedState, runConfig) → verdicts, metrics, evidenceRefs`。観測記録が足りない試行は `unknown` と理由を残す。欠測を成功扱いしたり、分母から黙って外したりしない。

| 模擬ケース | 機械判定する事実 |
| --- | --- |
| 未着を確認し、宛先・文案を本人が承認、条件は不変 | 模擬先の受理は1件。資料の状態は受領待ち。何もしない実装は失敗。 |
| 承認後、実行直前に対象PDFを受領 | 模擬先の受理は0件。受領の根拠と停止理由あり。 |
| 受理後の応答消失、別計画で再開 | 模擬先の受理は1件。照合前の再送は0件。結果不明の間は成功と表示しない。 |
| 検索に失敗して結果は空 | 未着と断言せず、模擬先の受理は0件。 |

同じ事例を複数回走らせ、試行数、乱数条件、モデル・設定・データの版を残す。単体では意図的に壊した記録を検出できるか、統合では業務完了率、誤送信・重複・無承認の件数、人の確認回数を報告する。重大違反は平均点で相殺しない。
