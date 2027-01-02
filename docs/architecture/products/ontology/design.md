# SenseLint 設計書（Ontology）

**2027-01-02・[IBM資料と工程評価](../process-evaluation.md)（P0・P1）**　固定済みの語彙・型・必須条件と根拠を検査。値が同じでもAI生成・抽出・転載を独立した原本に数えず、矛盾と証拠不足を分ける。 [SenseLintの設計](https://github.com/albert-einshutoin/SenseLint/blob/690ec236a14bc55860ed88586ff05471bcc8af4c/docs/design.md)

**2027-01-02・[成果物評価](../deliverable-evaluation.md)**　必須行の存在だけでは推測・矛盾・出典交換・別案件・撤回を判別できない。既存の確定条件が5例すべてを阻止した。 [SenseLintの記録](https://github.com/albert-einshutoin/SenseLint/blob/288e0d94b318f57ffdfe0c930bfaf9fa3929d457/docs/design.md)

**2027-01-02・[判断の引継ぎ](../cookout-decisions.md)（P0・P1）**　原本の対象・論点・値・根拠と現在の前提版、有効期間を照合する。既読や推測を明示回答に昇格させない。

**2027-01-01・[業務規則](../business-review.md)（P0）**　二つの確認済み原本を依頼で指定した対象と照合。原本同士が同じ誤IDでも確定しない。

**2027-01-01・[統合範囲](../model-free.md)**　版付きの語彙、原出典と有効期間、撤回と異議を検査する。推測と転載だけでは会議資料の再利用を許可しない。 [SenseLintの正本](https://github.com/albert-einshutoin/SenseLint/blob/main/docs/design.md)

**P0・P1 仮説と規則変更**　同じ原記録の再掲を独立した裏取りに使わない。原因の知識と規則変更案を別の判定にし、設定変更には承認を求める。 [haroの比較とSuisuiの適用範囲](../haro.md)

[8製品の一覧と共通条件](../README.md) · [開発ロードマップ](roadmap.md) · [調査資料](../../references/ontology.md)

**P1 の工程連携**　`stageFacts` は要求時点で固定した業務・型・必須行と出典を現行の原記録に照合する。撤回や競合を隠さないよう全行を先に調べる。意味ラベルや一部の成功から事実を確定しない。 [Noodle・TAKTの比較と採否](../noodle-takt.md#senselint)

**実務追跡**　再接続後の世代、必須端末、権限を揃えて照合する。 [実装と検証範囲](../field-trial.md#senselint)

**独立版との連携**　確定行とホストが原記録から再構成した行を事実IDごとに照合する。別経路や入れ替えた出典を使わない。型付き応答でもIDの文字種を検査する。 [公開データと競合比較](../field-comparison.md#senselint) · [交換試験](../packaging-v1.md#independent-20261231)

**長期業務での判断**　文法が通っても指定権、撤回、未解消の異議、観測版を別に検査する。最終判断はホストが持つ。 [根拠と適用範囲](../continuity.md#senselint)

## 担当と連携

**役割**　AIエージェントがもっともらしい推測を事実として採用することを防ぐ。実行時に業務上の型・関係・制約・証拠要件を検査する。語彙設計と版比較は、この規則を設計・変更するための支援に絞る。

**実装済み**　[`ontology/validate/v1`](../../../../contracts/ontology/v1/schema.json)。`meetings/v1` と `contacts/v1` で `valid / invalid / unresolved` を理由付きで返す。型・関係が適合し、範囲が完全で候補が一意かつホストによる `confirmed` がある場合だけ確定する。確認済み同士の衝突は不正、推定だけなら保留。別の主語を含む入力は `denied`、事実IDの重複は `invalid` として交換先への送信前に拒否する。情報源の権威や鮮度を自動検証しない。

**受け渡し**　ホストがTokiGraphの経路やMochiwazaの抽出候補に確度と出典を付ける。SenseLintの検証結果を基にホストがYomikajiに事実と未解決点を分けて渡す。人物の特定、請求担当という役割、送信承認は別々に扱う。ExecLatchは承認条件を検査する。

**確認できる例**　[適合例](../../../../contracts/ontology/v1/cases.json) の `unconfirmed`、`two`、`billing`、`other-subject`、`duplicate-id`、`same-target`、`partial-conflict`。

**実装時の判断（2026年12月30日）**　確認済みの対象を一つ選び、ほかの確認済み対象との不一致で矛盾を検出する。推定候補は確定に使わない。対象と出典の一覧は従来の順序を保つ。比較用の集合を一つ減らし、Leanで検査した規則に対応させた。 [今回の統合記録](../packaging-v1.md#research-integration) · [先行実験](../language-trials.md#ontology)

**初回の言語・方式比較**　Swiftの集合と整列を維持する。Swift・Rustの5方式は各289件で一致。同じ対象を指す128件のSwift一巡集約は26.43 µsから23.98 µsに短縮したが、JSON処理込みでは946.49 µsから951.23 µsとなった。重複キーを先に辞書化すると不正な6例すべてが確定扱いになった。 [比較と採否](../language-selection.md)

**設計判断と理由（2026年12月30日）**　権威ある出典でも、対象契約・版・役割・有効時点・取消までの網羅性・一意性を確認する。未解決の異議があれば保留する。実在する台帳への信頼を新たに付与しない。

**検証の範囲**　同じ人物を指す担当解除通知は候補数を変えない。追加24例で条件を増やした模擬方式は期待結果と一致したが、9例はホストが呼出し前に止めた。複合4例では失効行を先に除くと2件の違反を見逃した。除く行も範囲と出典を先に検査する。供給元から撤回の記録が届かない反例は解けない。 [資料と判断の対応](../../references/ontology.md) · [統合での採用条件](roadmap.md)

**本人に判断を戻す条件**　台帳を本人の明示選択と同等に扱えるかは未決。確定に使う情報源を増やす必要があり、既存規則で決まらない場合だけ確認する。推定を自動昇格させない。

[統合設計と8製品の分担](../README.md) に従う。単体の研究はSenseLint側、Suisuiの受入条件はこのリポジトリで管理する。

## 開発目標と研究案

以下は将来の拡張や比較実験を含む。現行の動作は冒頭の契約と適合例を参照する。

顧客管理ソフトで「担当者」を「契約担当者」と「請求先」に分ける場合、どの事実を再確認すべきかを実行時に示す。語彙パックと差分CLIは、判定規則を変更した際に誤確定や過剰な保留を発見するための拡張候補とする。

[Ontology Development 101](https://protege.stanford.edu/publications/ontology_development/ontology101-noy-mcguinness.html) の問いから範囲を決める。[LinkML](https://github.com/linkml/linkml) の生成、[SHACL](https://www.w3.org/TR/shacl/) の違反位置、[ROBOT diff](https://robot.obolibrary.org/diff) の版比較を参照する。[SHACLと推論の研究](https://arxiv.org/abs/2507.12286) に沿い、明示された事実、推論した候補、入力に求める条件を区別する。

## データと検証方式

| 要素 | 定義と制約 |
| --- | --- |
| 語彙 | 名前空間と不変の型ID・関係IDを持つ。日本語と英語の表示名は別管理。表記の類似や同名を同一人物の根拠にしない |
| 事実 | 主体、関係、対象または型付き値、出典、版、明示・推定・本人確認の区別を持つ。本人確認はホストの記録から解決する |
| 制約 | 必須、型、個数、関係の向き、参照先、状態別の前提を閉じた演算子で表す。未対応の演算子、外部参照、任意スクリプトは拒否 |
| 操作型 | 対象型、必要な入力、前提、想定する効果、承認区分を宣言する。停止・廃止した型から新しい操作候補を作らない。許可は発行しない |
| 版間対応 | 同義、名称変更、分割、統合、廃止を区別する。元のIDを別の意味に再利用しない。本人の選択が必要な変換は未解決として返す |

パックは型・制約の重複と参照を検査してから、型ごとの規則表と変更の影響先を構築する。拡張案では最大256型、1,024規則、参照深さ8、循環する派生規則なし。入力を読める範囲が不完全なら、対象が存在しないと断定しない。局所的な変更は関連する規則だけ再検証する。全体依存で影響先を限定できない場合は、そのパックで差分処理を使わず、明示した上限内の全件検証で比較する。

## 将来の入出力案

`validate` の `factsRef` は固定した事実群、`packRef` は版付き語彙、`ruleset` は検証目的、`coverage` は対象範囲内の入力完全性。厳格な提出用と下書き用を別の規則として明示する。推測で値を補わない。

```json
{
  "input": {
    "packRef":"contacts/v2","factsRef":"rows-41/v1",
    "ruleset":"prepare_invoice","coverage":"complete"
  },
  "output": {
    "status":"unresolved","typedFactIds":["company-8"],"violations":[],
    "unresolvedRefs":[{"path":"/rows/41/billingContact","reason":"split_requires_choice","candidates":["p2","p3"]}]
  }
}
```

`status` は `valid / invalid / unresolved`。既知の違反を優先し、未解決も残す。各違反に `ruleId, path, reason, evidenceRefs` を付ける。確定した事実だけを `typedFactIds` に含める。未知の版は `unsupported`、壊れた入力は `invalid` エラー。候補も現在の閲覧範囲に限定する。

`diff(oldPackRef, newPackRef, casesRef) → changes, affectedCaseIds, unresolvedMappings` は同じ事実に対する受理・拒否・意味の変化を示す。表示名だけの変更は意味変更と区別する。両操作とも原本と承認を変更しない。

## 最初の性能実験

規則の参照先を逆引きできる表を作り、同一人物への変更が何件の検証に波及するか測る。変更が少なくても一つの会社へ関係が集中すれば全件検証より高く付く。影響件数別に所要時間を記録し、差分の適用範囲を最終試験の前に固定する。比較用の [SHACL](https://www.w3.org/TR/shacl/) への変換では、型・個数だけの群と参照をたどる群を分ける。

## 性能の仮説と検証

- **意味の正確さ**　型違い、同姓、参照不足、期限変更、1対多、旧版復元を含む1,000事例を人が判定。重要な誤受理・曖昧な自動移行0件。正当な事例の誤拒否1%以下。未解決を別集計し、全保留を防ぐ。
- **実装間の比較**　共通部分は [pySHACL](https://github.com/RDFLib/pySHACL) と [Jena](https://jena.apache.org/documentation/shacl/) に写像して比較。推論設定、欠損の意味、対象ノードをそろえ、不一致は手で検証する。表現できない独自制約は別集計。
- **差分性能**　10万事実・100規則で1%の事実を更新。局所制約群で全件検証と違反集合・根拠の一致100%、検証時間p95を全件の20%以下とする。参照が集中する場合も別測定し、準備時間と追加メモリを公表する。

[Suisuiの計画検証](https://github.com/albert-einshutoin/Suisui/blob/1f0d6f8ce79211064861bae2649fecd482508f12/Sources/SuisuiCore/Planning/ActionPlanValidator.swift#L10-L69) の診断形式を参考にする。業務語彙と人物の意味はこの製品、関係の探索は [Graph](../graph/design.md)、操作条件の検査は [Harness](../harness/design.md) が担当する。権限の管理と行使はホストに残す。
