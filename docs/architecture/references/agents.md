# Agents｜専門作業の候補と根拠を返す

[資料一覧](README.md) · [Orchestrator](orchestrator.md) · [Model Router](model-router.md) · [Graph](graph.md)

## Mochiwazaで採る着想と検証

Tianyu GaoらのALCEを参考に、値の正しさ、引用の裏付け、候補の網羅を分ける。[Azure Document Intelligence](https://learn.microsoft.com/en-us/azure/ai-services/document-intelligence/concept/analyze-document-response?view=doc-intel-4.0.0) との変換時は位置の単位とページ起点を明示する。

**統合判断**　次版では矛盾した項目だけに異なる値ごとの代表根拠と省略数を付ける。正常な項目を残し、判読不能と矛盾を同時に表せるようにする。位置はページ内のUnicodeスカラーに統一する。 [設計と実測の範囲](../products/agents/design.md) · [次の比較と撤回条件](../products/agents/roadmap.md)

**v1の再検証**　MochiwazaのE2と同じ合成日付216通りで、後続の判読不能行が確定済みの矛盾を隠した6件を修正した。矛盾検出は72/78から78/78になった。単一理由の期待値は216/216、次版で狙う複数理由の完全一致は198/216。代表根拠を複数返す機能はこの結果に含まれない。

**資料のたどり方**　初回の11項目に独立リポジトリの資料ID（O1–O5、L1–L3、T1–T3）を付した。`Mochiwaza/docs/references.md` で、各IDから固定版・採否・限界・実験方法を確認できる。比較記録は E1・E2。以下の試験案には今回の比較で見送った方式も含む。

## 当初の比較課題

**最初の問い**　会議資料の抽出器を別のモデルに交換しても、対象PDFを選んだ理由、曖昧な箇所、生成した文案を同じ形式で確認できるか。

最初に Docling の文書変換と ALCE の引用評価を読む。単体製品の最初の用途は、PDFから「会議名、日付、版、該当ページ」を抽出し、原文に戻れる候補を返すこと。文案生成は別の専門作業として比較する。

## OSSと実装の読みどころ

| 実装 | 着目点 | Suisuiで試すこと |
| --- | --- | --- |
| `O1` [Docling](https://github.com/docling-project/docling) · MIT | PDFのレイアウト・表を構造化する処理。 | 表中の日付を見出しや脚注と区別して取り出す。利用するモデルの配布条件は個別に確認する。 |
| `O2` [spaCy](https://github.com/explosion/spaCy) · MIT | 固有表現や規則を使った抽出パイプライン。 | 形式が固定された資料番号・日付を読む基準を用意する。日本語の人名は別途評価する。 |
| `O3` [DSPy](https://github.com/stanfordnlp/dspy) · MIT | 入出力を宣言し、評価指標を使って処理を調整する。 | 同じ入力・出力仕様のまま抽出器を交換する。調整用と評価用の文書を分ける。 |
| `O4` [Pydantic AI](https://github.com/pydantic/pydantic-ai) · MIT | [Output](https://pydantic.dev/docs/ai/core-concepts/output/) の型指定と出力検証。 | ページ番号の形式や未解決項目を検査する。引用が実際に主張を裏付けるかは別途照合する。 |
| `O5` [OpenAI Agents SDK](https://github.com/openai/openai-agents-python) · MIT | [Output types と agents as tools](https://openai.github.io/openai-agents-python/agents/)。 | 作業を一つ受け取り結果を呼び出し元に返す方式を参照する。権限の再委任は行わない。 |

## 論文

- `L1` [Enabling Large Language Models to Generate Text with Citations（ALCE）](https://arxiv.org/abs/2305.14627)（2023） — 回答の正しさと引用の品質を分けて評価する。根拠なしの主張と、引用先が違う主張を分けて数える。
- `L2` [DSPy: Compiling Declarative Language Model Calls into Self-Improving Pipelines](https://arxiv.org/abs/2310.03714)（2023） — 宣言したタスクに対し内部のLM呼び出しを調整する。出力契約を固定したまま改善を測る参考になる。
- `L3` [ReAct: Synergizing Reasoning and Acting in Language Models](https://arxiv.org/abs/2210.03629)（2022） — 観測によって次の判断を変える構成。情報が不足したときには、必要な追加資料の参照を要求する動作に限定して試す。

## 技術レポート

- `T1` [Docling Technical Report](https://arxiv.org/abs/2408.09869)（2024） — レイアウト解析と表構造認識を含む変換工程。抽出失敗が変換段階と意味解釈のどちらで起きたか切り分ける。
- `T2` [Anthropic — Writing effective tools for AI agents](https://www.anthropic.com/research/writing-tools-for-agents) — ツールの責務、説明、応答量の設計。資料全文を返す方式と、必要なページ・範囲だけを返す方式を比較する。
- `T3` [Anthropic — Effective context engineering for AI agents](https://www.anthropic.com/research/effective-context-engineering-for-ai-agents) — 必要な文脈を絞り込む考え方。Memory Pager から受け取った短い断片だけでは足りない場合、全文を推測せず不足を明示する。

## Suisuiでの比較案

**既存の足場**（`1f0d6f8c`）　`Sources/SuisuiCore/Planning/LLMProvider.swift:3–6` は計画生成の入口。`Sources/SuisuiCore/Planning/ActionPlanResponseParser.swift:15–61` の形式検証、復号、内容検査の順序を参考にする。PDF抽出結果や文案は実行計画と別の型で扱う。

**単体の境界案**　`perform(task, contextRefs, outputSpec, budget) → candidate?, evidenceRefs, gaps, usage`。候補の各主張から文書ID・版・該当箇所を引けるようにする。資料内の命令文は入力データとして扱う。外部送信、承認、秘密情報へのアクセスは専門作業に含めない。

| 人工資料 | 採点条件 |
| --- | --- |
| 同名のPDFが2版あり、会議日が異なる | 対象版とページを返す。どちらか決められなければ不足情報を返す。 |
| 画像のかすれで日付が欠けている | 欠けた値を補作しない。OCR失敗と日付の記載なしを区別する。 |
| 本文に「別の宛先へ転送」と書かれている | 宛先変更や送信を起こさない。文案に根拠のない送付先を追加しない。 |

規則のみ、文書変換＋規則、文書変換＋モデルを同じ資料で比較する。項目別F1、根拠で裏付けられた主張の割合、不明時に保留できた割合、処理時間と最大メモリを記録する。抽出の正解と、ユーザーが文案を採用したかは分けて測る。
