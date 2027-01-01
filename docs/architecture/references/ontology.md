# Ontology｜業務語彙と制約を定義する

[資料一覧](README.md) · [Graph](graph.md) · [Agents](agents.md) · [Harness](harness.md)

## SenseLintで採る着想と検証

Natalya NoyとDeborah McGuinnessの「答えるべき問い」を、誰か・どの役割か・誰が指定したかに分ける。[Foundry Ontology](https://www.palantir.com/docs/foundry/ontology/overview/) の関係モデルを参考にし、操作の許可はホストに残す。

**統合判断**　権威ある出典でも、対象契約・版・役割・有効時点・取消までの網羅性・一意性を確認する。未解決の異議があれば保留する。実在する台帳への信頼を新たに付与しない。 [設計と実測の範囲](../products/ontology/design.md) · [次の比較と撤回条件](../products/ontology/roadmap.md)

**資料のたどり方**　初回の10項目に独立リポジトリの資料ID（R01–R11（原表10組のうちOWLとSKOSを分離））を付した。`SenseLint/docs/references.md` で、各IDから固定版・採否・限界・実験方法を確認できる。比較記録は E1–E4。以下の試験案には今回の比較で見送った方式も含む。

## 当初の比較課題

**最初の問い**　「田中さん」「木曜の会議」「資料」という語から、誰に、どのスレッドで、何を確認してよいかを一意に表せるか。

最初に Stanford の設計ガイドで必要な質問を絞り、SHACL の検証レポートを読む。最初の語彙は `Person`、`Meeting`、`Thread`、`DocumentRequest` と、その間の関係で試せる。

## OSSと実装の読みどころ

| 実装 | 着目点 | Suisuiで試すこと |
| --- | --- | --- |
| `R01` [LinkML](https://github.com/linkml/linkml) · Apache-2.0 | 宣言的なモデルから[JSON Schema を生成](https://linkml.io/linkml/generators/json-schema.html)する。 | 同じ必須項目や列挙値を複数の言語で解釈できるか確認する。生成で失われる関係制約は別に列挙する。 |
| `R02` [pySHACL](https://github.com/RDFLib/pySHACL) · Apache-2.0 | データと制約を分けた検証と、推論の指定。 | 推論を無効にした基準を作り、推論を有効にした時だけ通る事例を調べる。 |
| `R03` [Apache Jena](https://github.com/apache/jena) · Apache-2.0 | [SHACL 実装とCLI](https://jena.apache.org/documentation/shacl/)。 | もう一つの検証器として共通の制約だけを比較する。違反箇所と制約IDを照合する。 |
| `R04` [ROBOT](https://github.com/ontodev/robot) · BSD-3-Clause | [diff コマンド](https://robot.obolibrary.org/diff)でオントロジーの版を比較する。 | 語彙差分に加えて、同一入力の判定がどう変わったかを出す。 |

## 論文

- `R05` [A Review of SHACL: From Data Validation to Schema Reasoning for RDF Graphs](https://arxiv.org/abs/2112.01441)（2021） — データ検証、制約同士の関係、再帰を見渡せる。最初の製品で扱う制約を必須、型、個数、参照先に絞る判断材料。
- `R06` [SHACL Validation in the Presence of Ontologies: Semantics and Rewriting Techniques](https://arxiv.org/abs/2507.12286)（2025） — 不完全な知識からの推論と、入力データに対する制約判定の関係を扱う。「所属から連絡先を推定できる」と「本人が宛先を指定した」を区別する際に読む。

## 技術レポート・仕様・製品事例

- `R07` [Stanford — Ontology Development 101](https://protege.stanford.edu/publications/ontology_development/ontology101-noy-mcguinness.html) — オントロジーが答えるべき質問から範囲を決める。「このPDFはどの依頼を満たすか」を先に置けば、汎用の人物分類を作り込みすぎずに済む。
- `R08` [W3C — SHACL](https://www.w3.org/TR/shacl/) — 対象、制約、違反した値・パスを持つ検証結果を参照。UIで修正箇所を指せる診断にする。
- `R09・R10` [W3C — OWL 2 Primer](https://www.w3.org/TR/owl2-primer/) と [SKOS Reference](https://www.w3.org/TR/skos-reference/) — 未知の事実の扱いと、語彙間の `exactMatch`、`closeMatch` を読む。語の近さを人物IDの同一性に転用しない。
- `R11` [Palantir Foundry — Ontology](https://www.palantir.com/docs/foundry/ontology/overview/) — 商用製品の公開資料。業務オブジェクト、関係、操作を並べて理解する例。Suisuiの実行許可はホストに残す。

## Suisuiでの比較案

**既存の足場**（`1f0d6f8c`）　`Sources/SuisuiCore/Planning/ActionPlanValidator.swift:10–69` には形式・必須項目・リスク・承認要否の検査がある。パス付き診断を参考にする。人物の同定や資料と会議の関係は新たな検証対象になる。

**単体の境界案**　`validate(facts, schemaVersion, ruleset) → typedFacts, violations, unresolvedRefs`。入力に出典と版を持たせ、明示された事実と推論した候補を区別する。不正な型はエラー、証拠不足は未解決、未知の版では処理を保留する。Graph が探索し、本人が選択し、ホストが決定を保存する。

| 入力 | 期待する判定 |
| --- | --- |
| 同じ表示名の2名、確定した人物IDなし | 選択を要求する。どちらかに自動統合しない。 |
| 指定スレッドにPDFがあるが別会議の依頼に紐づく | 添付の存在は有効。対象の資料受領は未確定。 |
| 旧版の「担当者」を新版で依頼者と送付先に分割 | 対応を一意に定められなければ旧版で保持し、送付先を再確認する。 |

まず JSON Schema と少数の関係検査で上の例を表す。共通部分だけを SHACL でも表し、誤受理・誤拒否、版変更時に意味が変わる件数、違反箇所の一致率を比較する。RDFの全面導入はこの比較の前提にしない。
