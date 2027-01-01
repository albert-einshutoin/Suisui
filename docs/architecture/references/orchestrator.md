# Orchestrator｜次の一手と停止理由を選ぶ

[資料一覧](README.md) · [Loop](loop.md) · [Agents](agents.md) · [Harness](harness.md)

## Yomikajiで採る着想と検証

Adam Fourneyらの計画と進捗の分離を参考に、完了済みでも依存する事実が変わった部分だけを再検証する。[Step Functions Redrive](https://docs.aws.amazon.com/step-functions/latest/dg/redrive-executions.html) の成功済み処理を残す考え方は、同じ前提を再確認できる場合に限る。

**統合判断**　共通して使える可逆な準備に限定し、依存元の照合費と作り直しの上限を先に引く。枠が足りなければ待つ。片案を勝手に確定しない。 [設計と実測の範囲](../products/orchestrator/design.md) · [次の比較と撤回条件](../products/orchestrator/roadmap.md)

**資料のたどり方**　初回の11項目に独立リポジトリの資料ID（R01–R11）を付した。`Yomikaji/docs/references.md` で、各IDから固定版・採否・限界・実験方法を確認できる。比較記録は E0–E4。以下の試験案には今回の比較で見送った方式も含む。

## 当初の比較課題

**最初の問い**　水曜15時に資料が見つからないとき、「未着を確認できた」「確認できない」「送信結果を照合中」の違いに応じて次の一手を変えられるか。

最初に Building effective agents と LangGraph の Interrupts を読む。固定手順で解ける依頼を基準にして、曖昧な依頼や途中変更で再計画がどれだけ役立つかを測る。

## OSSと実装の読みどころ

| 実装 | 見る箇所 | Suisuiで試すこと |
| --- | --- | --- |
| `R01` [LangGraph](https://github.com/langchain-ai/langgraph) · MIT | [Interrupts](https://docs.langchain.com/oss/python/langgraph/interrupts) と [Persistence](https://docs.langchain.com/oss/python/langgraph/persistence)。中断したノードは再開時に先頭から実行される。 | 確認前のコードが再実行されても外部操作が重複しないよう、提案を返す位置を決める。 |
| `R02` [OpenAI Agents SDK](https://github.com/openai/openai-agents-python) · MIT | [agents as tools の例](https://github.com/openai/openai-agents-python/blob/main/examples/agent_patterns/agents_as_tools.py) と [Handoffs](https://openai.github.io/openai-agents-python/handoffs/)。 | PDF抽出では専門家が結果を返す。対話担当の交代が必要な場合だけ、引き継ぐ入力や範囲を選ぶ。 |
| `R03` [Microsoft Agent Framework](https://github.com/microsoft/agent-framework) · MIT | Python と .NET のエージェント・ワークフロー構成。 | 言語に関係なく、次に必要な作業と返却形式を同じデータで表せるか比較する。 |
| `R04` [Deep Agents](https://github.com/langchain-ai/deepagents) · MIT | 計画と専門作業の委譲を一つの環境に組み込む例。 | 単一担当と複数担当を比較する。内部の作業リストは再計画で捨てられるようにする。 |
| `R05` [Temporal TypeScript SDK](https://github.com/temporalio/sdk-typescript) · MIT | [Workflow Definition](https://docs.temporal.io/workflow-definition) の決定性。 | 同じ履歴から再現すべき判断と、新たに計算してよい候補の境界を決める。長期待機は Loop に戻す。 |

## 論文

- `R06` [Magentic-One](https://arxiv.org/abs/2411.04468)（2024） — 主担当が計画・進捗・立て直しを管理する構成。何が未解決か、どの観測で再計画したかを取り出す。
- `R07` [Why Do Multi-Agent LLM Systems Fail?](https://arxiv.org/abs/2503.13657)（2025） — 14種類の失敗を設計、担当間の不整合、検証の3群に整理する。作業重複、担当間の前提違い、早すぎる終了などに分類して改善箇所を探す。
- `R08` [Towards a Science of Scaling Agent Systems](https://arxiv.org/abs/2512.08296)（2025） — 分解可能な課題と順番に強く依存する課題で、複数担当の効果が変わる。担当を増やす前に比較対象と総予算をそろえる。

## 技術レポート

- `R09` [Anthropic — Building effective agents](https://www.anthropic.com/research/building-effective-agents) — 固定手順、振り分け、並列化、動的な作業分解の使い分け。会議照合は固定手順、資料の要点抽出は交換可能な専門作業として比較する。
- `R10` [Anthropic — How we built our multi-agent research system](https://www.anthropic.com/research/multi-agent-research-system) — 並列調査での分担やコンテキスト、費用の事例。複数資料の独立した読み取りに絞って試す。
- `R11` [Microsoft Research — Magentic-One](https://www.microsoft.com/en-us/research/articles/magentic-one-a-generalist-multi-agent-system-for-solving-complex-tasks/) — 主担当から専門担当への指示と、観測を受けた計画の見直しを図で追える。

## Suisuiでの比較案

**既存の足場**（`1f0d6f8c`）　`Sources/SuisuiCore/Conversation/VoiceTaskConversationOrchestrator.swift:264–354` は会話を受け取り、確認状態も扱う actor。確認中のユーザー体験は維持し、意思決定の比較対象だけを小さく切り出す。

**単体の境界案**　`next(snapshot, trigger, capabilities, budget) → intent, reason, expectedRevision`。選べるのは追加観測、質問、専門作業の依頼、文案提示、照合要求、待機、終了など。ホストが版と権限を検証する。古い版の提案は破棄し、最新の観測で再判断する。

| 観測 | 選ぶ行動 | 避ける行動 |
| --- | --- | --- |
| 田中さんが2名、人物ID未確定 | 候補を示して本人に確認 | 名前だけで宛先を決定 |
| 指定範囲を完全に確認し未着、会議前 | 根拠付きの確認文案を提案 | 承認の省略 |
| 検索障害または確認範囲の不足 | 再観測の必要性を示すか、確認不能と報告 | 未着と断言 |
| 元の操作の応答が消失 | 既存操作の照合を要求 | 新計画で同じ催促を新規発行 |

単体では同じ事例に対して許容される行動集合、余計な手数、停止できない割合を測る。統合では固定手順、単一モデル、複数担当の順に、同じ承認条件と予算で完結率、確認回数、総費用を比較する。新方式は提案の記録だけで比較し、実行権を二重に持たせない。
