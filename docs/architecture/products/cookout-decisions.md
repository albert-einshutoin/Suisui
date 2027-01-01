# 8製品で判断を引き継ぐ条件

2027-01-02　[業務レビュー](business-review.md) ・ [各製品の責務](README.md) ・ [交換手順](packaging-v1.md)

## 比較対象と採否

| 対象 | 観測した挙動 | Suisuiの判断と理由 |
| --- | --- | --- |
| [Cookoutの既読と再通知](https://github.com/mattpocock/cookout/blob/489f2febaf3f68b7a5fc38ccff5100c1286306d7/docs/learn.md#ack) | 既読位置は同じ会話の過去分も進める。発言がないと3日後、その7日後に通知し、以後は活動まで止める | P0 既読と対応を分ける。後の発言を読んでも他の案件の判断は残す。P1 通知回数を制限する考えを採用。全業種共通の日数では当日締切に間に合わない |
| [起床失敗後の再配送試験](https://github.com/mattpocock/cookout/blob/489f2febaf3f68b7a5fc38ccff5100c1286306d7/app/modules/cli/tests/server/runner-redeliver.test.ts#L64-L84) と [一斉通知の判断記録](https://github.com/mattpocock/cookout-decisions/issues/101) | 起動に2回失敗した後に手動で再配送できる。エージェントの一斉呼出しを制限する | P0 重複の抑止を採用。通知の再配送が可能でも、結果の分からない送信や返金を繰り返す根拠にはならない。資料内のメンションに実行権を与えない |
| [Skills #1622](https://github.com/mattpocock/skills/pull/1622) の[判断記録](https://github.com/mattpocock/skills/blob/6e4d39b9e546c4ab7fd0f1ffb6906f97707a45af/skills/engineering/setup-matt-pocock-skills/decisions.md) | 選択と棄却理由、可逆性、影響範囲、判断者、実装、レビュー、置換関係を別々に残す | P0 判断の根拠と実装状態を分離して採用。記録先をGitHubに集約する案は見送る。私的な業務の参照や却下理由を外部へ複製せず、リポジトリ内のADRも維持する |
| [試行中の一括レビュー](https://github.com/mattpocock/skills/blob/6e4d39b9e546c4ab7fd0f1ffb6906f97707a45af/skills/in-progress/decision-review/SKILL.md) | 一覧への返信で指摘されなかった項目をレビュー済みとし、明示的な置換がない矛盾も要約にまとめる | P1 本人が決める論点の集約は採用。無指摘を同意に読み替えない。新しい発言だけでは古い判断が無効になったことを証明できない |

PRは確認時点でDraft。比較対象は上記の固定版にある個別規則。Cookoutのサーバー、外部モデル、実際の利用者による介入を同条件で計測したものではない。

## 製品別の比較結果

リンクは各製品で検証したコミットの記録。行ごとに分母と正解が異なる。すべて合成試験で、公開規則から作った対照を含む。

| 製品と原本 | 観測 | 取込の判断 |
| --- | --- | --- |
| [Yomikaji](https://github.com/albert-einshutoin/Yomikaji/blob/71370eded21275b9f4ba89f79ea4685ac987b6ea/docs/decisions.md) | 24条件で手順と履歴の照合が24件一致。直近優先は再利用18件中13件が誤適用 | 同じ論点を集約する。担当や版が変わる場合は再検証する |
| [NemuOki](https://github.com/albert-einshutoin/NemuOki/blob/c9d093828b9b72509314fd0de53fe186d5fd7934/docs/reminders.md) | 20条件で通知候補の過剰0/14、見逃し0/6。固定日数の候補は8/14、1/6 | 再通知の提案だけを返す。実行の再試行は行わない |
| [TokiGraph](https://github.com/albert-einshutoin/TokiGraph/blob/eaaf9f3db779210e0ad8f186f3ef3a4bbf23e24c/docs/decision-study.md) | NetworkXとの1,458条件と一括判定23,328条件が一致。影響を受けない単一候補の提示269件で誤提示0件 | 置換先と再点検対象を分け、明示された依存だけをたどる |
| [SenseLint](https://github.com/albert-einshutoin/SenseLint/blob/e3df6da2f4688956b59e394d6d4c248a64b058d5/docs/decisions.md) | 50回の再生で照合後の再利用8件、誤適用0件。従来の語彙検査への投影では16/24件が誤適用 | 記録の状態と原本を照合してから採用する |
| [ExecLatch](https://github.com/albert-einshutoin/ExecLatch/blob/c5f25554b0723004c0f7886ac9dc0d80368e7668/docs/verification.md) | 停止対象1,436件のうち承認だけの照合は8件を誤許可。対象集合と可逆性を加えると0件 | 承認後の宛先差し替えも検査し、実行したとの報告だけなら照会に回す |
| [Mochiwaza](https://github.com/albert-einshutoin/Mochiwaza/blob/20f4929ac2f0fa61236f312b0e9ee44691bdf9fe/docs/references.md#e17) | 業務IDだけで担当を選ぶと無効な40件中32件を誤適用。原文と照合すると0件。有効16件は維持 | 資料の種別・個人・原文位置を確認し、候補から担当を確定しない |
| [EriMichi](https://github.com/albert-einshutoin/EriMichi/blob/4a78910580c4668b5def15be915600c350ae5e28/docs/references.md#x19) | 729条件で明示同意と追加制約を適用。129件を選択、誤選択0件。保留357件、確認81件、失効162件 | 判断の重要度と影響から厳しい方の品質下限・費用上限を使う |
| [EvalFolio](https://github.com/albert-einshutoin/EvalFolio/blob/b2a9d6af91f0cb83a1ed8970ed9bda158c367cda/docs/decision-metrics.md) | 全8枠で受理監査は成功。判断の正しい再利用を採点できた6枠で一致し、残り2枠は保留 | 受領成功と正しい判断を分け、欠測を含む率に上限と下限を付ける |

## ローカルで判断を記録して引き継ぐ

[業務レビュー](business-review.md)の入力に次の2項目を追加する。例は同一出荷について2製品が同じ選択を求めたときの初回。確認済みの原本が0件なので、両者の既読状態にかかわらず `ask` は1件になる。

```json
{
  "snapshot": {"revision":"r1","currentRevision":"r1","policyRef":"rules-v1"},
  "decisions": {
    "scope":"warehouse",
    "complete":true,
    "records":[],
    "originals":[],
    "needs":[
      {"product":"Yomikaji","topic":"priority","kind":"choice","read":true},
      {"product":"SenseLint","topic":"priority","kind":"choice","read":false}
    ]
  }
}
```

- [ホストの型と照合処理](../../../Sources/SuisuiCore/App/BusinessReview+Decisions.swift)は読取専用。`scope`、業務、対象、前提版、規則を呼出元が固定する。対象と前提の版は依頼内容・判断者の権限・関係資料が変わった時点で更新する。資料本文やモデル出力から判断履歴や本人の同意を作らない。
- `needs` は最大32件。同じ論点は同一の意味を表す固定IDを使う。`choice` は本人の選択、`technical` は担当側の再検証。既読 `read` と対応 `handled` は記録であり、判断・権限・結果を兼ねない。承認は既存の `gate` で扱う。
- `records` は保持した履歴、`append` は追加する明示決定。合計128件まで。同じIDの同一内容は1件にまとめ、衝突は拒否する。`originals` は呼出元が独立に取得した本人の明示決定の原本。未取得なら省略して再照会する。空を確認したときだけ空配列にする。照合は渡された範囲に限り、原本の真正性やアクセス権は呼出元が確認する。
- 例えば次の行を `append` に入れ、独立して読み取った同じ行を `originals` に入れる。期間は開始秒を含み終了秒を含まない。`reasonRef` は採否と棄却理由の記録、`impactRef` は影響範囲への参照。決定済みの方針は実装前から参照できる。`implementedIn` と `reviewedBy` は別々の任意の記録。置換時は新しいIDを割り当て、同じ論点の旧IDを `supersedes` に列挙する。時系列だけでは置換しない。

```json
{
  "id":"d1","scope":"warehouse","task":"sum_receipts","target":"delivery-8",
  "revision":"r1","policyRef":"rules-v1","topic":"priority","value":"quality",
  "decidedBy":"owner","evidenceRef":"note-7","reasonRef":"criteria-1",
  "impactRef":"internal","reversible":true,"rejected":["speed"],
  "validFrom":"2027-01-01T00:00:00Z","validUntil":"2030-01-01T00:00:00Z",
  "supersedes":[],"dependsOn":[]
}
```

結果の `decisions.records` を呼出元で保持し、次回の `records` に渡す。原本は毎回更新する。`reused` は採用した判断ID、`invalidated` は置換・失効・依存による再点検対象。`verify` は再検証する論点。未照合の副作用があれば `next=reconcile` と元の操作IDが優先される。原本未取得、判断の対立、期限切れ、担当者不明から操作許可は生じない。

`open` は本人の未決論点。`ask` は新たに提示する論点。実際に提示したものだけ、その `ticket` と `event, consumed, lastActivity, attempts, limit, quietSeconds` を `presented` の1行に保存する。2回目以降の通知の判定には `lastReminder` も必要。チケットは対象・版・規則・論点・対立する判断ID・期限が一致した場合にだけ再利用する。`afterSeconds` は次に確認するまでの秒数、`attempt` は今回提案する通知回番号。消費済みや上限到達では候補を出さない。実配信の前には呼出元が同じチケットと回番号を一度だけ確保する必要がある。CLIは常駐、予約、実配信、DB保存をしない。

[会議確認](../../../Sources/SuisuiCore/App/MeetingReview+Workflow.swift)では、組込用の担当確認・経路制約・最終操作検査を追加した。これらの入口は試験から呼び出し、通常画面の自動実行は追加していない。独立CLIのv1は従来と同じ通信範囲。

## 復旧と失効の回帰条件

元の送信結果が不明なまま資料の版が変わっても、業務は元の操作IDで照会する。3件の回答が対立した後で1件だけ失効したら、旧チケットによる通知を止めて根拠を再照合する。原本が未取得のときは新規質問を出さない。

判断BがAに、CがAとDに、DがCに依存し、Eを独立とする。Aが有効ならC・Dを保留し、Aが失効したらA・B・C・Dを保留する。Aごとに子孫を照会してエラーを起点の保留に読み替える方式ではBを誤って使えた。TokiGraphの一括判定で循環と確定した失効の両方を返す。Eはどちらでも使える。

## P2の固定条件

[業務レビュー試験](../../../Tests/SuisuiCoreTests/BusinessReviewTests.swift)で10業種30件の各入力を、新規、有効、失効、原本欠落、判断の対立、明示置換の6条件で再生する。各条件で8製品が同一論点を要求する。元の期待値で資料が揃った10件と承認待ち1件だけを選択可能な段階とし、各2条件で計22件に有効な回答がある。残りを再利用すると誤適用。正解と観測の出典を分け、EvalFolioで全180枠を採点した。

| 規則 | 不要な再質問 | 再利用 | 誤適用 |
| --- | ---: | ---: | ---: |
| 選択可能なら毎回質問 | 22 | 0 | 0 |
| 選択可能なら末尾の記録を採用 | 0 | 55 | 33 |
| 原本・適用条件・依存を照合 | 0 | 22 | 0 |

照合後の再質問率は0/180、再利用率は22/180、誤適用率は0/180。再利用可能な22件に限ると正しい再利用は22/22。本人の介入時間は180件すべて欠測。提示の提案と実際の送信・作業時間は別に記録する。実業務での削減率、端末をまたぐ排他、外部サービスの受領保証はこの試験では判定しない。

## 検証の再現

Suisuiのルートで次を実行する。180条件の比較は `testDecisionMetricsAgainstIndependentExpectationsAcrossAllIndustryInputs` に含まれ、テスト件数とは一致しない。

```sh
swift test --disable-automatic-resolution --jobs 3 --filter 'BusinessReviewTests|MeetingWorkflowTests|ProductBoundaryTests|ArchitectureBoundaryTests|LocalTriageTests'
```

[独立ビルドと交換試験](packaging-v1.md#直接ビルドと試験)では、上表の8コミットと取込版の40ファイルを照合した。v1の適合例154件、通信境界88件、単独8通りと一括1通りの交換に成功した。交換試験と付随する計測で独立CLIを合計388回呼んだ。新しい判断の再利用と失効の検査は上記のSwift試験が担う。
