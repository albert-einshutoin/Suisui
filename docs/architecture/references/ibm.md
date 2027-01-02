# IBM関連資料とSuisuiの採否

2027年1月2日。[工程評価と330件の再現方法](../products/process-evaluation.md) · [8製品の役割](../products/README.md)

## 動画から得た検証課題

指定2本と関連6本は配信元の公開概要と章立てを照合した。最初の講演は講演録と著者記事も参照。全編の映像・音声の確認、動画内のデモの性能追試は含まない。IBM所属登壇者の外部講演、IBM Technologyの動画、他機関を含む研究を分けて扱う。

| 参照箇所 | 判断 |
| --- | --- |
| [Tejas Kumar のハーネス講演](https://youtu.be/hUCn9ZnXujQ) 26:26・42:19・45:50、[講演録](https://ai.engineer/talks/hUCn9ZnXujQ-build-coding-agent-harness-from-empty-loop)、[著者記事](https://tej.as/blog/how-to-build-a-coding-agent-harness) | 実行前の権限と予算、実行後の結果、処理の順序を分ける。ローカルモデルを使うデモから品質や省費用を推定しない。 |
| [Skills vs. Subagents](https://youtu.be/Ui3NfHhkhZI) 02:31・04:07・10:08以降 | 技能の読込みと別の文脈への委任を別軸で比較。現在の会議確認は単一技能で足りる。委任を権限追加の手段にしない。 |
| [Evals in AI](https://youtu.be/NdrSPm6NCdk) 18:30・21:11、[Building AI Evaluations You Can Actually Trust](https://youtu.be/oWVmQDqZ7tw) 28:51・1:00:04 | 工程の重大反例と既知の成功をともに残す。合成正解との照合は採点ロジックの検査。人との一致率には独立評価が要る。 |
| [Context Engineering](https://youtu.be/BwXremQ-i6I) 04:35–07:32 | 汚染・注意分散・ツール混同・矛盾を、転載、過剰取得、呼出先違い、相反する記録の反例に変換。 |
| [MLflow](https://youtu.be/iZX6d0OdZys) 03:56、[Orchestrator Agents & MCP](https://youtu.be/Ons1Fv3IE4U)、[Agentic AI Frameworks](https://youtu.be/ZVPlLaehjLk) | 呼出し単位の記録を採用。既存のローカルなポートで検証可能なため、外部の記録基盤、常駐サーバー、別のフレームワークは導入しない。 |

## 論文・技術資料と比較の限界

- [Continuous Process-Level Evaluation](https://arxiv.org/abs/2610.01833)。論文では数値条件に合格した175試行中162試行に別の逸脱を検出。評価器依存の結果であり、Suisuiの失敗率には換算できない。実行前の正解固定、工程別の検査、失敗の連鎖を数えすぎない扱いを採用。独立した根本原因の自動同定は保留。
- [ST-WebAgentBench](https://arxiv.org/abs/2410.06703)。規則を守った完結だけを数える着眼点を採用。Suisuiでは未完の正しい報告も採点に合格し得るので読取完了を別に出す。原論文のウェブ操作やスコアとは直接比較できない。
- [Governance by Construction](https://arxiv.org/abs/2605.20874)・[OpenAPI契約の比較](https://developer.ibm.com/tutorials/agent-harness-engineering-openapi-tool-contracts/)・[業務方針の実行時検査](https://research.ibm.com/publications/towards-enforcing-company-policy-adherence-in-agentic-workflows)。ツールを絞り、直前に現在の主体・能力・宛先を照合する。手順書や生成物から承認を復元する案は退けた。同じ最終結果でも引数・順序が違う場合を別試験にした。
- [From Plan to Action](https://arxiv.org/abs/2604.12147)・[異種情報源の文脈取得](https://research.ibm.com/publications/efficient-context-retrieval-for-data-centric-agents-over-heterogeneous-sources)。計画の良否と遵守、検索精度と取得量を分離。独立した読取同士は依存順だけを検査。上位候補だけで網羅済みとする方式は、重要な原本を落とし得るため見送る。
- [AssetOpsBenchの紹介](https://research.ibm.com/blog/asset-ops-benchmark)・[一次論文](https://arxiv.org/abs/2506.03828)、[ITBenchの紹介](https://research.ibm.com/blog/it-agent-benchmark)・[一次論文](https://arxiv.org/abs/2502.05352)。役割ごとの操作と外部状態を別に確かめる。紹介記事を取得できない場合は論文の範囲で判断。今回の10業種は自前の合成依頼で、両ベンチマークを実行した結果ではない。

## 運用と導入の判断

- [Measuring Agents in Production](https://proceedings.mlr.press/v306/pan26a.html) とIBM Institute for Business Valueの[利益・投資回収](https://www.ibm.com/thought-leadership/institute-business-value/jp-ja/report/agentic-ai-profits)、[拡張](https://www.ibm.com/thought-leadership/institute-business-value/report/scale-agentic-ai)、[企業業務](https://www.ibm.com/thought-leadership/institute-business-value/report/agentic-ai-enterprise-operations)を参照。対象業務・期間・比較相手・人手・実請求を揃える。調査回答や見通しからこの製品の費用対効果を算定しない。
- [IBMの評価解説](https://www.ibm.com/jp-ja/think/topics/ai-agent-evaluation)・[実行ハーネス](https://www.ibm.com/think/insights/beyond-conversational-ai-why-forward-deployed-engineers-need-harness-for-real-execution)・[評価ワークフロー](https://developer.ibm.com/learningpaths/watsonx-orchestrate-agentops/agent-evaluation-workflows/)。計測単位を固定し、成果物・操作・運用を別々に検査する。公開サービスへの業務データの転送は行わない。
- [CUGA](https://research.ibm.com/blog/cuga-agent-framework)・[BeeAI](https://research.ibm.com/blog/ai-agent-reliability-beeai)。計画・ツール・信頼性を比較する材料とした。再開、承認、評価の責任を既存8製品に保ち、自律的な再試行やツールの動的解放を既定にしない。
