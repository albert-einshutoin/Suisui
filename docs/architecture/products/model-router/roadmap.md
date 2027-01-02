# Model Router 開発ロードマップ

**2027-01-02・[IBM資料と工程評価](../process-evaluation.md)（P0〜P2）**　729条件で129選択・誤選択0。別の5経路は結果のみで完了4、経路込みで完了1・違反2・保留1・不明1。既存環境に限定。Graniteの取得と推論は本人指定で保留。実モデル切替には同じ業務・端末・評価版で品質、遅延、実請求、介入時間を揃える。合成費用を転記しない。 [単体の計画](https://github.com/albert-einshutoin/EriMichi/blob/955720a084285f89f4b61494cba1c95431ceab64/docs/roadmap.md)

**2027-01-02・[成果物評価](../deliverable-evaluation.md)**　未使用の異なるモデルで品質下限、確定費用、遅延、本人の介入を揃えてから経路変更を判断する。欠測なら切り替えない。 [EriMichiの記録](https://github.com/albert-einshutoin/EriMichi/blob/c806577a9dfbb6e568cee1158e46355970c35cdc/docs/roadmap.md)

**2027-01-02・[判断の引継ぎ](../cookout-decisions.md)（P0・P1）**　同じ候補で規則変更・同意撤回・品質下限を検査する。実額と遅延は同条件の記録が揃ってから比較する。

**2027-01-01・[業務別検証](../business-review.md)（P1）**　未登録・停止・混在時の誤経路を追う。端末内推論の計測は規則実行とは別に扱う。

**2027-01-01・[次の検証](../model-free.md)**　共有負荷で待ち時間込みのp95、未使用の分野別記録で品質と保留を検証する。見込みのキャッシュ節約を支出上限から差し引かない。 [EriMichiの正本](https://github.com/albert-einshutoin/EriMichi/blob/main/docs/roadmap.md)

**P2 工程別の費用・時間**　同品質の実測で完了1件当たりの確定請求、途中保留、過剰な事前保留、時間超過を比較する。 [採用理由と今回の検証](../haro.md)

[8製品の一覧と共通条件](../README.md) · [設計書](design.md) · [調査資料](../../references/model-router.md)

**P2 の工程連携**　予測額・上限額の両方で比較済み。次は実請求の確定額、未使用枠、工程別品質と待ち時間を同じ履歴で測る。並行する案件の残高拘束と解放はホストの台帳で検証する。 [Noodle・TAKTの比較と採否](../noodle-takt.md#erimichi)

**実務追跡**　追加のMuSR 124件は同一総枠で77件に到達したが換算費用4.36倍、予算比例では全保留。GPQAは2件不足。既定を維持し、独立した候補記録と高負荷時の待ち込みp95を再検証する。 [実装と検証範囲](../field-trial.md#erimichi)

**次の統合条件**　同額の群で結果が逆転したため代理得点での一律配分は見送り。未処理も含む分野別品質下限、実請求と応答時間、64候補の負荷別p95を同時に測る。 [長期業務の検証](../continuity.md#erimichi) · [先行比較](../field-comparison.md#erimichi) · [交換試験](../packaging-v1.md#independent-20261231)

## 今回の判断と次の検証

**追試結果と再検討条件**　IDを1回だけ整列する案は、重複のない64候補で2回ともp95が悪化したため見送った。ID長、共通接頭辞、重複率を固定した負荷に加え、実利用の候補分布と変換費、全除外理由の順序で再評価する。 [今回の統合記録](../packaging-v1.md#research-integration) · [先行実験](../language-trials.md#model-router)

現行の適格性判定と費用・p95・IDの順を維持する。一律5%・50msの端末優先は見送る。予測値が同点のときの端末優先も比較候補にとどめる。端末限定や外部利用の同意を優先する。

固定規則と同費用の混合基準を用意し、言語・用途別の品質下限と禁止経路0件を先に確認する。正解率低下1ポイント以内で有料推論費20%削減が目標。統合時に再試行込みの費用が増えたり一群でも品質を割れば現行順を維持する。

[比較結果と理由](design.md)は設計判断に使う。以下は段階ごとの目標で、単体で採用した方式も統合の合格条件を満たすまで既定にしない。

## 最初に作るもの

8件の合成入力と手計算した候補表を用意する。規則だけで解決、端末限定、回線断、ID重複、人物不明、予算不足、校正期限切れ、正常な外部利用を各1件。正解には選択IDだけでなく、候補ごとの除外理由を記す。

| 段階 | 成果物と実施順 | 次へ進む条件 |
| --- | --- | --- |
| 0　規則の固定 | [既存テスト](https://github.com/albert-einshutoin/Suisui/blob/1f0d6f8ce79211064861bae2649fecd482508f12/Tests/SuisuiCoreTests/LocalTriageTests.swift)との対応表、候補・費用単位・ポリシー版の契約 | [現行の適合例](../../../../contracts/model-router/v1/cases.json)18件の判定が一致し、候補順を変えても結果が同じ |
| 1　単体選択器 | ネットワークなしの規則版と比較CLI。禁止条件を選好スコアから隔離する | 全候補禁止、上限ちょうど、残量不足で誤選択0件。判定理由だけで除外を追える |
| 2　費用対品質 | 日英・混在の固定出力表、固定経路・規則・校正方式の曲線。検証用データで閾値を選ぶ | [性能目標](design.md)を最終保留群で評価。改善を証明できない群は規則を維持 |
| 3　耐障害性と配布 | 価格改定、モデル差替え、候補停止、端末能力差を再現。ライブラリと再現コマンドを配布 | 版不一致で古い校正を使わず、第三者がローカル分類の費用表を再現 |
| 4　Suisuiへの接続 | 現行経路だけが推論を実行する状態で新しい選択を記録。次に許可された1用途に限定 | 同じ依頼で二重送信がなく、実通信・業務完了率・p95・RSSが事前基準内 |

## 実験の順番と見送り条件

- [#387](https://github.com/albert-einshutoin/Suisui/issues/387) と [#388](https://github.com/albert-einshutoin/Suisui/issues/388) から用途別の特徴・正解・分割を受け取る。[#389](https://github.com/albert-einshutoin/Suisui/issues/389) の許諾・モデル版・端末実測が揃った候補のみ比較する。[#390](https://github.com/albert-einshutoin/Suisui/issues/390) のRankerはタスクの順位を返す。[#391](https://github.com/albert-einshutoin/Suisui/issues/391) のSLMは依頼を構造化する。どちらもRouter自身の学習とは別工程。
- [#393](https://github.com/albert-einshutoin/Suisui/issues/393) は後続候補。[#379](https://github.com/albert-einshutoin/Suisui/issues/379)・[#380](https://github.com/albert-einshutoin/Suisui/issues/380) と接続する場合は機能差とデータ区分を入力へ写像し、対象外フィールドを送らない。新モデルの成功だけで通常経路を有効にしない。
- 追加呼び出しが多い群では一段方式を先に比較する。校正が崩れた版を無効化し、直前の検証済み規則を現在の権限で再評価する。安全な候補がなければ棄権し、既送信の依頼は自動再送しない。
