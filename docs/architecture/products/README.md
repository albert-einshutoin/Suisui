# Suisui と独立開発する8製品の設計・ロードマップ

[IBM関連資料と工程評価](process-evaluation.md)に、8製品の採否、10業種330入力と別の工程検査330件、独立版の固定先を記録した。

[10業種の成果物評価と手順改善の検証](deliverable-evaluation.md)に、固定した正解、必須項目と重大な誤り、未確認の扱い、8製品の採否を記録した。

[Cookout・Skillsの比較と判断の引継ぎ](cookout-decisions.md)に、8製品からの質問をまとめる条件、失効の影響、通知と権限の境界、合成180条件の再生手順を記録した。

[帳票・引継ぎの追加条件](business-review.md#形式を指定した帳票と再開)と[実行台帳・累積費用・障害復旧](field-trial.md#日次記録と集計の分離)に、実測と合成試験を区別する条件を記録した。

[10業種の業務規則と再検証](business-review.md)に、読取専用の `suisui-cli work review`、独立8製品の役割、入力・権限・再開条件をまとめた。

[独自学習を行わない8製品の統合と検証](model-free.md)に、今回の採否、組込と単体の境界、検証結果、次の条件をまとめた。

[haroの比較と8製品の採否](haro.md)に、同じ原因の再通知、根拠の独立性、未確認の引き継ぎ、必須工程の時間枠とC ABI・Node-APIの実測を記録した。

[Noodle・TAKTの比較、8製品の採否、統合試験](noodle-takt.md)にP0の再開・再計画、P1の根拠確認と並列読取、P2の必須工程の費用枠を記録した。通常の1操作と、追加の観測を要求する組込用の判定を区別する。

[30日間の実務追跡と8製品の追加検証](field-trial.md)を開始した。[請求の配賦・復旧試験](field-trial.md#確定請求と復旧試験)と[縦書きの日欄](field-trial.md#mochiwaza)、[64候補の経路選択](field-trial.md#erimichi)を追記。実際の業務状態と障害注入の結果、単体の研究と本番採用を分けて記録する。

2026年12月31日版 · [独立ビルドと交換試験の記録](packaging-v1.md) · [v1 契約](../../../contracts/README.md) · [調査資料](../references/README.md)

## 新しい対話で引き継ぐ前提

Suisuiはローカル優先のPersonal AI Platform。本人が一度頼んだ仕事を、前提の変更や中断をまたいで追い、約束したこと・実行したこと・未確認のことを区別する。自分で調べられることは許可された範囲で調べ、価値判断と実行承認は本人に残す。

単体の契約、配布版、競合の固定版と反例は各製品で管理する。[長期業務の完結・復旧と費用](continuity.md)に現在の到達点と残る課題、[前回の競合比較](field-comparison.md)に最初の採否、[取込内容と独立版の交換試験](packaging-v1.md#independent-20261231)に再現手順をまとめた。独立製品のCLIを交換先に指定するのは開発時の検証に限る。

8製品はそれぞれ単独で導入・評価・交換でき、Suisuiは最初の統合先となる。職種や業界を一つに絞る必要はない。会議資料の確認は共通の試験例であり、各製品の用途を限定しない。各行の設計書冒頭に、現在の契約と次の検証を分けて記す。

## やることとやらないこと

**[Suisui](../../../README.md)** はユーザーが選んだ文書、権限、時刻、業務状態を管理し、必要な製品を呼び出す。承認の取得、実行直前の再確認、保存、外部操作と結果の照合も担当する。製品の判定を二重実装せず、提案・抽出成功・監査合格から本人の承認を推定しない。

| 独立リポジトリと担当 | やること（v1） | やらないこと | 単体で追う指標と計画 |
| --- | --- | --- | --- |
| [Yomikaji](https://github.com/albert-einshutoin/Yomikaji) · [Orchestrator](orchestrator/design.md) | `next` で根拠・制約・予算から次の意図を1件返す | 計画の保存、起床、実行や承認 | [完結率・不要な質問・誤再利用](orchestrator/roadmap.md) |
| [ExecLatch](https://github.com/albert-einshutoin/ExecLatch) · [Harness](harness/design.md) | `check` で最新の操作内容と承認の対応を実行前に検査 | 承認の発行、試行予約、送信や受理の確認 | [誤許可・誤拒否・追加遅延](harness/roadmap.md) |
| [NemuOki](https://github.com/albert-einshutoin/NemuOki) · [Loop](loop/design.md) | `step` で保存状態とイベント1件から次状態と再観測・照合の要否を返す | 常駐タイマー、業務判断、通知や自動再送 | [放置・重複・復帰遅延](loop/roadmap.md) |
| [SenseLint](https://github.com/albert-einshutoin/SenseLint) · [Ontology](ontology/design.md) | `validate` で会議資料・請求担当の型、関係、確認状態を検証 | 資料探索、抽出、情報源への権限付与 | [誤確定・不要な保留](ontology/roadmap.md) |
| [TokiGraph](https://github.com/albert-einshutoin/TokiGraph) · [Graph](graph/design.md) | `query` で有効時と観測時を区別し、依頼から資料への2段の経路と出典を返す | 閲覧権限の決定、本文取得、検証結果の採点 | [経路と出典の精度・検索時間](graph/roadmap.md) |
| [Mochiwaza](https://github.com/albert-einshutoin/Mochiwaza) · [Agents](agents/design.md) | `extract_meeting` で日英テキストから会議情報と原文位置、欠落・矛盾を返す | 資料探索、PDF変換、汎用OCR、事実の確定 | [項目と根拠の精度・確認時間](agents/roadmap.md) |
| [EriMichi](https://github.com/albert-einshutoin/EriMichi) · [Model Router](model-router/design.md) | `route` で適格な処理先を予測費用、p95、IDの順に選び、除外理由を返す | モデルの実行、品質測定、同意取得や決済 | [禁止経路・同等品質での費用と遅延](model-router/roadmap.md) |
| [EvalFolio](https://github.com/albert-einshutoin/EvalFolio) · [Evaluation](evaluation/design.md) | `score` で1操作の試行・承認と独立した受理記録を照合 | 証拠収集、実行許可、再試行や完了処理 | [違反の見逃し・誤警報・判定不能率](evaluation/roadmap.md) |

**回答済みの方針**　Yomikajiはゴールと制約から有効な成果を再利用して立て直す。ExecLatchはまず実行直前の承認検査を磨く。NemuOkiは確認待ちも追い、結果不明のまま再実行せず、業務別に調整できるようにする。SenseLintはAIが推測を事実として扱うのを防ぐ実行時検証を主軸にし、語彙設計をその支援に絞る。これらは目標を含む。

**再質問を減らす基準**　上の分担、開発動機、最初の業種、既存の契約は聞き直さない。各製品の設計判断と比較記録を読み、未検証の技術課題には担当側で反例を作って比較する。試験方法や推奨案を本人の決定に数えない。

**本人に確認する境界**　許可された手戻りの上限、業務固有の締切や介入時間、事実として信頼する台帳、外部利用の同意など、既存設定で決まらず今回の結果に影響する条件に限る。必要な承認は省略しない。具体的な影響と推奨案を添えて、一度に一つだけ扱う。

## 製品の所有範囲と接続順

製品ごとに契約・実装・単体試験・比較結果・配布物を管理する。ホストがポートを介して必要な製品だけを呼び、アダプターで業務データを変換する。製品間の直接呼び出し、共通の業務DB、他製品の内部型、常駐サービスを要求しない。Suisuiが業務の正本・権限・時計・永続化・UI・承認・外部操作と結果確認・統合試験を担当する。他アプリも同じホスト境界で利用できる。

### 判断が重なるときの優先順

| 境界 | どちらが何を決めるか | Suisuiが守る条件 |
| --- | --- | --- |
| NemuOki と Yomikaji | 再開の時機と残手数／再開後の意図 | 消費済み・待機・予算切れを再計画で解除しない |
| Yomikaji と ExecLatch | 提案／具体的操作への直前検査 | 提案を実行許可に使わない。許可判定だけでは実行しない |
| ExecLatch と NemuOki | 再実行の遮断／未照合の追跡 | 結果不明でも照会先は元の操作一つ。取消・予算切れでも記録を捨てない |
| TokiGraph と SenseLint | 時点・経路・出典／型・役割・確定条件 | 閲覧範囲と根拠の信頼性をホストが確認。候補数だけで確定しない |
| Mochiwaza と SenseLint | 候補と原文位置／その意味と制約 | 抽出の成功を受領や宛先確定に読み替えない |
| EriMichi と Mochiwaza | 処理先選択／選択済み入力の処理 | 制約と同意を先に固定。技能が独断で別の外部処理先を呼ばない |
| ExecLatch と EvalFolio | 実行前条件／事後の独立観測 | 実行許可、受理件数、実宛先、成果の達成を別々に扱う |
| Memory Pager と TokiGraph | 候補の取得・文脈構成／許可済みの経路探索 | 必要時だけQZTで原本を読む。検索漏れを不存在の証明にしない |

同じ操作で複数の製品が返す `reconcile` は、一度のプレビューで `(scopeRef, workId, operationRef)` 一組に収束する。起床イベントIDや計画の版をキーに含めない。NemuOkiの状態に操作があれば元の参照と照合し、YomikajiとExecLatchが同じ対象を要求した場合にのみ返す。別操作や食い違った状態は拒否する。待機・取消・重複は新規の照会を起こさない。これは読み取り用の結果で、プロセスをまたぐ排他や配達保証は未実装。実行に進む段階ではホストが既存台帳に照合待ちを一意に記録し、再起動・同時起床・遅着を模擬先で検証する。

### 現行の読み取り専用プレビュー

「水曜15時までに木曜の資料が届かなければ、田中さんに一度だけ確認する」を例に、[MeetingReview.preview](../../../Sources/SuisuiCore/App/MeetingReview.swift) が資料を検査できる分岐を示す。[テスト](../../../Tests/SuisuiCoreTests/ProductBoundaryTests.swift)では選択・版・権限・受領を別々に確認する。

1. **再開**　NemuOkiが再観測を要求し、未照合操作がない場合に資料へ進む。台帳だけに残る開始済み・結果不明の参照も、取消や待機の処理前に起床状態へ反映する。開始済み・結果不明なら上記の照合に分岐し、文書を開かない。ホストが時刻、範囲、業務ID、版を照合する。
2. **探索と検証**　ホストが権限を確定できなければ照会しない。不可視辺を除いてTokiGraphへ渡し、許可範囲の観測が不十分なら `unknown` または `partial` とする。単体も不可視辺を探索対象から外す。交換応答の経路と網羅性を照合し、本人が選んだ業務・範囲・版・対象と、2本の辺のID・出典を順に照合する。選択した会議だけを含み必要範囲が1ページ目で完結するとホストが確認できなければ、文書を開かず未確定で止める。SenseLintで事実IDごとに原記録との対応も検査する。空集合から未着を推定しない。 過去との比較は[二時点の内部操作](packaging-v1.md#research-integration)に限り、両時点に現在の閲覧権を適用する。
3. **処理先と技能**　EriMichiで端末限定の抽出器を選び、ホストが選択時の文書・本文・版を再照合してからMochiwazaに渡す。原文のスカラー位置を照合する。確定した件名・日付が対象と違えば古い入力として拒否し、欄内や別見出し・表との矛盾なら未解決のまま残す。抽出成功だけで受領済みにしない。
4. **次の一手と実行条件**　ホストは抽出結果と受領事実を分けてYomikajiに渡す。ExecLatchは別に用意された操作案と承認を検査する。例えば資料が届いても日付が矛盾していれば、予算があるときは日付を確認し、催促を拒否する。次の意図と許可判定のいずれも外部実行を起こさない。
5. **独立した評価**　別の `audit` で試行と受理それぞれの業務ID・範囲・版・操作・ケース・実行を照合してからEvalFolioに渡す。独立した台帳が必要で、同じ台帳を異なる参照で指しても拒否する。同一操作の未消費の受理通知と現在の受理記録を照合した場合に限って、以前の保留をその場で解く。未照合中の受理ゼロは判定不能、二重確定などの観測済み違反は失敗になる。採点できなくてもプレビューは動く。件数が合っても宛先の正しさや資料受領は証明されない。

### 実行まで拡張する設計案

以下は仮想時計と模擬先で検証する将来の経路。全製品を固定順で呼ぶ必要はない。未着を判断できる範囲は指定された受信元に限定し、観測不足なら再観測か保留とする。

```mermaid
sequenceDiagram
    participant H as ホスト
    participant L as NemuOki
    participant O as Yomikaji
    participant D as TokiGraph / SenseLint
    participant A as EriMichi / Mochiwaza
    participant G as ExecLatch
    participant X as 模擬先
    H->>L: 期限通知、現在の状態と残り予算
    L-->>H: 再観測が必要
    H->>D: 資料の識別条件と範囲を照合
    D-->>H: 根拠、対象の版、確認できた範囲
    H->>O: 確定した事実と未解決事項
    O-->>H: 質問、文案作成、待機、照合、終了のいずれか
    opt 文案が必要
        H->>A: 許可した処理先で候補を作成
        A-->>H: 文案、出典、不足情報
        H->>H: 本人の承認後に再観測し、受領済みなら中止
        H->>G: 最新の事実、承認、操作枠を検査
        G-->>H: 許可、拒否、再承認、照合
        opt 許可かつホストが同じ版で実行枠を確保
            H->>X: 一つの試行
            H->>G: 結果分類を依頼（将来案）
            G-->>H: 受理、開始前失敗、結果不明など
        end
    end
```

EvalFolio は保存済みの観測と独立に取得した模擬先の状態を後から採点する。採点サービスの停止で通常の仕事を止めない。計画や検索の実装を交換しても、未解決の操作・受領済みの事実・次回時刻を維持する。

業務を再計画しても操作枠を引き継ぐ。承認後に資料が届けば催促を中止する。送信後の応答消失時は元の試行を照会し、判明するまで再送しない。会議開始で催促を終えても未照合の操作は追跡する。

必要時にホストはMemory Pagerで候補を検索し、QZTで原文を照合する。ORIGAMIは交換可能な推論候補、AegisVaultは本人確認の連携候補。検索結果・推論・本人確認だけで業務上の事実や送信承認を確定しない。

## 契約の読み方

製品別設計書の JSON は将来案を含む。実行可能な8操作の正確な項目と失敗例は、Suisuiの `contracts/<product>/v1/` にある `schema.json` と `cases.json` を参照する。

| 規則 | 合意する内容 |
| --- | --- |
| 正本と版 | 開発の正本は各製品の実装・`contracts/v1/`・`docs/`。Suisuiは[固定した版](../../../contracts/products.lock.json)と[取込手順](packaging-v1.md)で受け入れる。ここで統合条件を管理し、将来案や単体の採用判断だけでは切り替えない。 |
| 照合 | 要求は `schema, requestId, scopeRef, input`、応答は同じ3識別子と `output` または `error` の一方。現行v1の全要求では `workId, revision` を追加し、応答の `workId, expectedRevision` と照合する。範囲不一致は拒否、古い版は破棄して再観測する。IDは権限を付与しない。 |
| 値 | ID・版は空でない不透明な文字列。v1の日時はUTC秒精度。日程の時間帯はホストで解決する。処理時間は整数ミリ秒。省略できる項目は各スキーマに従う。明示的な null、重複キー、未知項目、非有限数を拒否する。空配列は列挙した結果が0件という意味で、網羅性は別に返す。 |
| 上限 | v1では1メッセージ1 MiB、深さ16まで。操作別の厳しい方を使い、超過を暗黙に切り捨てない。原本の参照はホストが権限・対象版を照合して必要な範囲だけを解決する。 |
| 失敗 | v1は `error = {code, reason}`。識別不能な通信エラーは `transportError`。不正入力 `invalid`、権限不足 `denied`、未対応 `unsupported`、古い版 `stale`、一時障害 `unavailable`、上限 `limit`、取消 `cancelled` を区別。外部結果が不明な `uncertain` は照合対象。自動再試行は既定0回。明示的に許可した一時的な読み取り失敗のみ、期限・回数内でホストが決める。 |
| 互換性 | 起動時に対象操作、契約版、上限、端末内動作、通信の要否を照合する。厳格な読取側には項目追加も事前合意が必要。保存形式・モデル・語彙・通信の版は別管理。提供側と利用側の同じ試験が通るまで切り替えない。 |

同一プロセスでは型付き関数、独立動作の試作は標準入出力のUTF-8 JSON Linesを基本とする。npmは型とクライアント、FFIは実測で変換費が支配的な処理、RPCは多重化・中断・隔離、Wasmは配布先で実行範囲を絞る必要が出た場合に検討する。最初から全方式を維持しない。

## 実装言語とアルゴリズムの選定

各製品がこの二つを研究開発の対象として管理する。操作ごとに利用者が待つ時間、誤判定の影響、資源・配布の制約を先に決める。現行Swift版を比較の基準にし、同じ言語で方式を、同じ方式で言語を替える。比較条件と採否は各製品の設計書・ロードマップに残す。新しいチャットでは[現在の実装と受入結果](packaging-v1.md#research-integration)を優先し、必要に応じて[初回の比較](language-selection.md)と[重点研究](language-trials.md)を参照する。技術的に判定できる選択を本人に戻さない。

SuisuiのUI、業務台帳、権限、承認、復帰と外部実行の責任は維持する。現在の組み込み版はSwift。候補にはRust、Zig、C、C++、[Blood（anomalyco/blood）](https://github.com/anomalyco/blood)、MoonBit、Bend 2等を含める。Leanによる性質の検証、Pythonによる評価、TypeScriptによるクライアント検査は、処理本体を選ぶ判断と分ける。

試作の高速化を採用する前に、受信したままの入力の検査、形式変換、データ所有権の移動、応答照合、起動と終了を含む費用を測る。v1では[共通ポート](../../../Sources/SuisuiCore/Products/ProductWire.swift)と各製品の再計算による照合を維持する。現行の固定値検査はSwiftの5ファイルに依存する。別言語の本番採用には[独立した配布物の検証と切替手順](../../product/roadmap.md#implementation-research)が必要になる。

## 最高水準をどう判定するか

1. **範囲を先に決める。** 同一のデータ、端末、利用権限、耐久性、同時実行数で、現行方式、単純な方式、利用可能な有力実装と比べる。機能や環境が揃わない製品は機能比較に限定する。各設計書の数値は初期の挑戦目標であり、既存Issueの基準や実測値と区別する。
2. **検証前に固定する。** 実装・モデル・データ・設定の版、OS、端末、電源状態、乱数、仮想時刻、評価手順と許容退行幅を記録する。合成データと許諾済み実データを分ける。同じ人物・会話・案件・テンプレート族の派生例を分割境界にまたがせない。調整は検証用データまでとし、最終評価分は候補凍結後に使う。
3. **正しさを先に判定する。** 指定の重大違反は試験中0件を要求する。未実行・測定欠落・空集合を合格にしない。失敗・保留・期限超過と分母を示す。有限の試験で0件でも無事故を保証しない。
4. **性能を比べる。** 同じ事例で順序を入れ替え、初回と定常時のp50・p95・p99、最大RSS、処理量、費用を分ける。目安は独立5実行以上、短い処理は各1万件以上。高価な推論は試行数と不確かさを明示し、少数のp99で判断しない。品質差は案件単位の対応付き再標本化で95%区間を取り、改善・非劣性を支えない場合は保留する。標本数は最小検出差から再設計する。
5. **主張を限定する。** 同じ制約で最良の比較対象を上回り、所定の品質・費用・負荷を守り、独立利用者が再現できた範囲を記す。公開課題だけの勝利、別機種の公表値、社内目標の達成だけで世界最高とは判定しない。結果表に各失敗例と採用を見送った方式も残す。

### 各製品の比較報告に残す項目

| 対象・条件 | 比較対象 | 候補 | 対応差と95%区間 | 判定の根拠 |
| --- | --- | --- | --- | --- |
| 正しさ・安全性 | 正常・異常・未判定の件数 | 同じ事例の結果 | 重大違反は1件ずつ提示 | 失敗例、根拠ID、再現条件 |
| 主な改善指標 | 比較対象の版と絶対値 | 候補の版と絶対値 | 単位と改善方向を明記 | 事前に固定した改善幅 |
| 副作用と負荷 | 処理率、時間、費用、RSS | 同じ測定点の値 | 許容する悪化幅と照合 | 変更した要素と見送る条件 |
| 統合効果 | 現行の業務完結率と確認回数 | 一つの製品だけ交換した結果 | 人が引き取った事例を含む | 採用、限定採用、保留、撤回のいずれか |

各ロードマップの段階は、前段の成果物を使って次の判断をする順序を示す。期間は基準実装とデータ作成を見積もれる段階で決める。独立版を出荷できても、統合で業務完結率が落ちた製品はSuisuiの既定にしない。

## 開発順と現行計画の接点

- **直近のSuisui**　[#460](https://github.com/albert-einshutoin/Suisui/issues/460)・[#611](https://github.com/albert-einshutoin/Suisui/issues/611)・[#386](https://github.com/albert-einshutoin/Suisui/issues/386) の先頭の計画を優先する。[#387](https://github.com/albert-einshutoin/Suisui/issues/387) で順位付けと依頼抽出の契約、[#388](https://github.com/albert-einshutoin/Suisui/issues/388) で評価データと学習前基準、[#389](https://github.com/albert-einshutoin/Suisui/issues/389) で権利・来歴・Mac性能、その後に [#390](https://github.com/albert-einshutoin/Suisui/issues/390) と [#391](https://github.com/albert-einshutoin/Suisui/issues/391) のオフライン実験。Evaluation の採点と Agents の限定抽出、Model Router の比較に流用できる。この3製品の完成を前提にしない。
- **実証と配布**　進行表の [#617](https://github.com/albert-einshutoin/Suisui/issues/617) は終了済みだが、関連PR [#640](https://github.com/albert-einshutoin/Suisui/pull/640) は調査時点でドラフト。会話内の訂正・承認、実音声、Calendarの結果、復旧の実証は個別に確認する。[#351](https://github.com/albert-einshutoin/Suisui/issues/351)・[#353](https://github.com/albert-einshutoin/Suisui/issues/353) で依存固定・データ保護の残作業を確認し、[#244](https://github.com/albert-einshutoin/Suisui/issues/244)・[#246](https://github.com/albert-einshutoin/Suisui/issues/246) の候補版証跡、[#407](https://github.com/albert-einshutoin/Suisui/issues/407) の10人以上・4週間以上の公開α判定を維持する。模擬の資料確認は別枠である。
- **独立研究の推奨順**　1人で順に試す場合は Evaluation の最小採点器を先に置き、抽出・選択の比較、Harness と Loop の障害再生、Orchestrator の途中変更へ進む。Ontology の小さな語彙を Graph の比較データと共有し、Agents の資料抽出を接続する。各単体試験は固定データで先行できる。後続候補のIssueは未選定のまま扱う。
- **独立配布**　8製品には各々ローカルの独立リポジトリがある。別の利用先が契約試験と性能測定を再現できる範囲を示してから、個別の公開・リリースを判断する。既存コードは利用箇所を調べてから小さく移し、ホストの実行経路は一本に保つ。

## 統合時の不変条件

ホストは `(scopeRef, workId, purpose, subjectRef, occurrence)` ごとに操作枠を一意にし、再計画でも維持する。承認には内容・対象の版・有効期限・ポリシーを束ねる。受理、本人への表示、資料受領を別の事実として保存する。外部通信をローカル取引に含めず、開始後の結果不明は元の経路で照合する。相手が照合不能なら人に戻す。直前観測と送信の隙間の変更は端末だけで排除できない。

[ADR 0006](https://github.com/albert-einshutoin/Suisui/blob/1f0d6f8ce79211064861bae2649fecd482508f12/docs/adr/0006-optional-connectors-and-knowledge-boundaries.md) のGmail送信・Slack自動投稿の制限、[ADR 0008](https://github.com/albert-einshutoin/Suisui/blob/1f0d6f8ce79211064861bae2649fecd482508f12/docs/adr/0008-mcp-paid-execution-boundary.md) の外部MCPの利用資格と読み取り・下書きを含む承認、[ADR 0012](https://github.com/albert-einshutoin/Suisui/blob/1f0d6f8ce79211064861bae2649fecd482508f12/docs/adr/0012-serialized-sqlite-ownership.md) のSQLite所有権、[ADR 0013](https://github.com/albert-einshutoin/Suisui/blob/1f0d6f8ce79211064861bae2649fecd482508f12/docs/adr/0013-voice-task-conversation-memory-boundary.md) の会話記憶の境界を維持する。新旧を同じ記録で比較し、同時に実行権を持つ実装は一つにする。切り戻す際も最新の事実、撤回、未照合操作は保存する。

コード参照の基準は [Suisui main の 1f0d6f8c](https://github.com/albert-einshutoin/Suisui/commit/1f0d6f8ce79211064861bae2649fecd482508f12)。初回調査時の205コミット差は解消し、統合検証は同基点の作業ツリーで行った。IssueやPRへの言及は初回調査時の記録。既存Issueの状態や完了条件は変更していない。
