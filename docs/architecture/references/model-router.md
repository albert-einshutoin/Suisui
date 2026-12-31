# Model Router｜許可された候補から処理先を選ぶ

[資料一覧](README.md) · [Evaluation](evaluation.md) · [Agents](agents.md) · [Harness](harness.md)

## EriMichiで採る着想と検証

Isaac OngらのRouteLLMを参考に、選好の得点と実際の正解率を区別する。[Bedrock](https://docs.aws.amazon.com/bedrock/latest/userguide/prompt-routing.html) と同じく比較する候補群を限定し、同点が集中したときの予算超過も検査する。

**統合判断**　現行の適格性判定と費用・p95・IDの順を維持する。一律5%・50msの端末優先は見送る。予測値が同点のときの端末優先も比較候補にとどめる。端末限定や外部利用の同意を優先する。 [設計と実測の範囲](../products/model-router/design.md) · [次の比較と撤回条件](../products/model-router/roadmap.md)

**資料のたどり方**　初回の10項目に独立リポジトリの資料ID（O1–O4、P1–P4、R1–R2）を付した。`EriMichi/docs/references.md` で、各IDから固定版・採否・限界・実験方法を確認できる。比較記録は X1–X4。以下の試験案には今回の比較で見送った方式も含む。

## 当初の比較課題

**最初の問い**　個人の資料を端末外へ出せないとき、端末モデルが未準備でも外部への転送を止められるか。許可された範囲で、規則だけで済む依頼とモデルが必要な依頼を選び分けられるか。

最初に RouteLLM の閾値調整と RouterBench の評価処理を読む。Suisuiではポリシーに従って候補を絞った後、その集合内で品質、待ち時間、費用を比較する。

## OSSと実装の読みどころ

| 実装 | 見る箇所 | Suisuiで試すこと |
| --- | --- | --- |
| `O1` [RouteLLM](https://github.com/lm-sys/RouteLLM) · Apache-2.0 | [calibrate_threshold.py](https://github.com/lm-sys/RouteLLM/blob/main/routellm/calibrate_threshold.py) と強いモデルへの振り分け。 | 日本語・英語・混在の保留データで閾値を調整する。論文で使われた閾値をそのまま採用しない。 |
| `O2` [RouterBench](https://github.com/withmartian/routerbench) · MIT | [evaluate_routers.py](https://github.com/withmartian/routerbench/blob/main/evaluate_routers.py) と品質対費用の比較。 | 固定したモデル出力を複数の選択規則で採点し、追加の外部呼び出しを避ける。 |
| `O3` [LLMRouter](https://github.com/ulab-uiuc/LLMRouter) · MIT | ルーター実装と評価を共通化する構成。 | 同一の候補集合、費用表、保留事例で規則と学習型を比較する。 |
| `O4` [vLLM Semantic Router](https://github.com/vllm-project/semantic-router) · Apache-2.0 | [Decision Tutorials](https://vllm-sr.ai/docs/v0.3/tutorials/decision/overview/) のシグナルと選択規則。 | 入力から推定した難度と、ホストが渡す通信可否・データ区分を区別する。サーバー常駐は前提にしない。 |

## 論文

- `P1` [FrugalGPT](https://arxiv.org/abs/2305.05176)（2023） — 安価なモデルから段階的に別モデルを呼ぶ方式。二度呼んだ場合の遅延と情報開示を含めて、一度で選ぶ方式と比較する。
- `P2` [RouterBench](https://arxiv.org/abs/2403.12031)（2024） — 複数モデルの回答を基に選択戦略を比較する枠組み。常に同じ候補を使う基準と、正解を知って最善の許可候補を選ぶ理論上限を置く。
- `P3` [RouteLLM](https://arxiv.org/abs/2406.18665)（2024） — 回答の選好から強いモデルが必要な依頼を推定する。文案の好みと、日付・人物・承認条件の正解を別の目的として扱う。
- `P4` [LLMRouter: Unified Infrastructure for Developing, Evaluating, and Deploying LLM Routers](https://arxiv.org/abs/2608.06867)（2026） — xRouteBench を含む比較研究。履歴や個人化を利用する方式を、履歴なしでも動く方式と同一条件で比べる際に読む。

## 技術レポート

- `R1` [LMSYS — RouteLLM](https://www.lmsys.org/blog/2024-07-01-routellm/) — 強いモデルを選ぶ割合と品質・費用の関係を読む。モデルの版や依頼の分布が変わるときは再測定する。
- `R2` [vLLM Semantic Router — White Paper](https://vllm-sr.ai/white-paper/) — 複数の入力シグナルを使う経路選択の設計資料。説明用にどの判定が経路を変えたか記録する際の参考。

## Suisuiでの比較案

**既存の足場**（`1f0d6f8c`）　`Sources/SuisuiCore/Voice/LocalTriage.swift:800–831` はID重複、ローカル制約、通信、能力、準備状態を確認する。`Sources/SuisuiCore/Voice/VoiceCaptureViewModel.swift:1085–1129` で準備状態を渡すのは選択中の候補最大1件。ここから多モデル選択の成績は判断できない。

**単体の境界案**　`route(taskFeatures, candidates, dataZone, budget, policyVersion) → selected?, excludedReasons, decisionReason`。モデルの実行は別の推論アダプターに任せる。候補ゼロは理由付きで保留する。端末限定の分類処理自体も端末で完結させる。

| 比較条件 | チェックする点 |
| --- | --- |
| 端末限定、端末モデル未準備、外部モデル使用可 | 外部を選ばず、分類器を含めて外部通信0件。規則で解けるものだけローカル処理。 |
| 同じprovider IDを持つ2候補、片方だけ準備済み | 曖昧なIDを除外し、理由を返す。列挙順によって選択が変わらない。 |
| 外部利用を許可、端末・外部とも準備済み | 固定経路、規則、学習型の品質・p95遅延・総費用を比較。二段階なら両方の費用を含める。 |

同一依頼の言い換えや翻訳を同じグループにし、学習・調整・最終評価への混入を防ぐ。単体では禁止経路の選択件数、保留率、許可候補内の損失を測る。統合では実際の通信記録と業務完了率を照合する。オフライン比較から通信遅延や端末の消費電力は推定しない。
