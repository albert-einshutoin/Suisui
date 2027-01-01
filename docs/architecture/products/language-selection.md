# 8製品の言語・アルゴリズム選定

2026年12月30日 · [設計の前提](README.md) · [契約](../../../contracts/README.md) · [取込・撤回の順序](../../product/roadmap.md#implementation-research)

**現在の判断**　[実装と統合試験](packaging-v1.md#research-integration)に採用範囲と適用先を記録した。以下は[重点研究](language-trials.md)より前の初回比較。

**初回の決定**　SuisuiはSwiftの型付きポートと現行の判断処理を維持する。製品ごとに実装言語、データ構造、アルゴリズム、配布方法を独立に選び続ける。別言語が有用な工程には試作・検証から導入する。製品側で有力な候補も、入力変換と安全確認を含むSuisui側の比較を通すまでアプリには組み込まない。

## 製品から受け取る判断

設計書は現在の採否、ロードマップは次の試験と撤回条件を記す。表中の測定は各製品固有の合成例。製品間の速度順には使えない。研究用の実装はv1の新しい公開APIにしない。

| 製品と設計書 | 単体での判断と根拠 | 次の試験 |
| --- | --- | --- |
| [Yomikaji](orchestrator/design.md) | 優先順に分岐。Rustの表引きは入力変換と出力復元を含めると利点を失った。 | [計画](orchestrator/roadmap.md) |
| [ExecLatch](harness/design.md) | 許可条件を順に評価。整数化を含む9候補で安定した改善がなかった。 | [計画](harness/roadmap.md) |
| [NemuOki](loop/design.md) | 履歴を直接分岐で処理。Rustの表駆動との混成で応答全体は短縮しなかった。 | [計画](loop/roadmap.md) |
| [SenseLint](ontology/design.md) | 集合と整列を維持。一巡で集約する案の改善はJSON応答まで含めると残らなかった。 | [計画](ontology/roadmap.md) |
| [TokiGraph](graph/design.md) | 二時点の入力検査と準備の共有を先に検討。訪問順を保つ隣接索引が候補。 | [計画](graph/roadmap.md) |
| [Mochiwaza](agents/design.md) | 分割・照合を維持。短いページと長いページで有利な走査方式が異なる。 | [計画](agents/roadmap.md) |
| [EriMichi](model-router/design.md) | 適格な候補の最小値を選ぶ。Rustへの文字列変換だけで現行の判定時間を超えた。 | [計画](model-router/roadmap.md) |
| [EvalFolio](evaluation/design.md) | 試行と受理を別の辞書で照合。Rustの整列は全要求での追試に進める。 | [計画](evaluation/roadmap.md) |

各独立リポジトリの `docs/design.md` と `docs/roadmap.md` に単体の判断を記録した。単体の測定記録は末尾の一覧からたどれる。

## 境界の比較

Swiftの現行版を基準に、[型付きポート](../../../Sources/SuisuiCore/Products/ProductWire.swift)と同一プロセス内のJSON交換で各製品の先頭の適合例を実行した。各新規プロセスで初回と定常1万回を分け、2経路の順を交互に入れ替えた。下表は5プロセスの定常p50の中央値、単位はµs。毎回、期待する応答全体を照合した。

| 製品 | 型付き呼出し | JSON交換 | 倍率 |
| --- | ---: | ---: | ---: |
| Yomikaji | 4.417 | 46.500 | 10.53 |
| ExecLatch | 6.334 | 51.417 | 8.12 |
| NemuOki | 5.833 | 49.750 | 8.53 |
| SenseLint | 5.542 | 51.458 | 9.29 |
| TokiGraph | 13.167 | 87.208 | 6.62 |
| Mochiwaza | 6.666 | 64.291 | 9.64 |
| EriMichi | 10.916 | 79.541 | 7.29 |
| EvalFolio | 6.167 | 54.333 | 8.81 |

両経路で要求を符号化し、バイト上限を検査する。交換側は受信時の再検査、応答の符号化・復号、範囲・版の照合、判断の再計算も含む。この差から符号化だけの費用を推定できない。CLIの起動やプロセス間通信は含まない。現行の小さい入力では、同じアプリ内の全操作をJSON経由にする利点を確認できない。隔離・配布の要件があるときに別途比較する。

### 別言語での契約確認

- 8製品の154組の要求・応答をRust（serde_json 1.0.157）とTypeScript（Node.js 24.22.1）でそれぞれ読み書きした。Swift側で要求を復号し、元の適合例、再実行した応答、ポートの結果または拒否理由と照合した。両方とも154組が一致した。Yomikajiは全22例の成功応答を各言語で独立にも生成し、Swiftで受け入れた。他の7製品の他言語版については、この試験では形式の往復だけを確認した。
- 誤受理を防ぐため、受信バイト列で長さ・深さ・文字コード・重複キー・数値表記を検査してから汎用の辞書やオブジェクトへ変換する。試作の一般的な読取方法では、`revision` の重複が両方で後勝ちとなり、`7e2` はRust側で `700.0`、TypeScript側で `700` に変わった。変換後に元の重複や指数表記を復元できない。両試作を未検査の入力に対する受付処理に採用しない。
- JSON Linesの区切りはLFに限定する。Mochiwazaの `line-boundaries` に含まれるU+2028を、比較用Pythonの `splitlines()` が本文途中で区切って停止した。LFだけで分割して同じ例を再試験した。文字位置の比較はUnicodeスカラー単位を維持する。

## Bloodを含む6言語と判断表の比較

比較対象は [Blood（anomalyco/blood）](https://github.com/anomalyco/blood) とする。今回は [v0.0.26](https://github.com/anomalyco/blood/releases/tag/v0.0.26) の公式macOS arm64配布物を公開SHA-256と照合した。[静的ライブラリの仕様](https://github.com/anomalyco/blood/blob/v0.0.26/docs/guide/ffi.md)に従い、Swiftから生成ヘッダーを介して関数を呼び、各呼出し直後のトラップ情報も検査した。同名の別プロジェクトは対象外。

### 何を測ったか

Yomikajiの未照合、取消、受領、判断待ち、根拠、候補、残手数、残時間の2値8軸、網羅性3種、利用可能な行動の16部分集合で12,288件。数値は0と上限、参照は合成値を使う。網羅性3種は判断時に完全か否かに圧縮する。13ビットの条件から9種類の判断を返し、Swiftで対象と根拠を戻した。C、C++、Rust、Zig、Bloodの境界は32ビットの整数1個を受けて1個を返す非公開の実験用C ABI。文字列やポインターの所有権移動はない。

現行Swiftの分岐、同じ条件に変換したSwiftと5言語の分岐、Swiftの8,192要素の表引きを比較した。現行の22例と12,288件で意図・理由・対象・根拠が一致した。網羅性や条件に意味を追加した際は圧縮による区別の喪失を再検証する。この範囲から全v1入力での等価性や計画全体の品質は主張できない。

### 変換、出力復元、正解照合を含む1判断あたりの時間

単発測定は時計の分解能に近いため、12,288件をまとめて測定した。各プロセスで試行順と事例順を変え、初回を除く80回のバッチ平均の中央値を取り、5プロセスで集計した。単位はns。通常のポートの入出力検査は下の別試験に含めた。

| 実装 | 中央値 | 各プロセスの最小〜最大 |
| --- | ---: | ---: |
| 現行Swift、入力型のまま判定 | 25.4 | 25.1〜26.4 |
| Swift、条件を圧縮して分岐 | 39.7 | 39.5〜41.3 |
| C | 40.0 | 39.4〜40.9 |
| C++ | 40.2 | 39.9〜41.0 |
| Rust | 40.2 | 39.6〜41.1 |
| Zig | 40.2 | 39.5〜41.0 |
| Blood | 42.1 | 41.4〜42.9 |
| Swift、条件を圧縮して表引き | 39.2 | 38.8〜39.9 |

表の初期化は別に中央値22.5µsを要した。現行の分岐は未照合や取消で早く終了できる。今回の圧縮方式では終了条件に関係なく能力一覧まで読み、出力を再構成した。**ここでは現行の分岐を採用し、整数化と全状態表への切替を見送る。** この観測は変換を含む方式の差で、言語固有の速度順位を示さない。

### 実際の交換検査と配布条件

12,288件を同じSwiftのJSON交換と再計算で照合した。判断関数だけBloodに差し替えた経路も全件一致した。5回の定常p50中央値はSwift 47.083µs、Blood 47.542µs。p95中央値は順に64.666、62.375µs。対になる各プロセスのp50差は−4.54%から+3.95%まであり、優劣は確定しない。全経路を含むプロセスの最大RSS中央値は14.67 MiBで、個別言語の常駐量は分離していない。

[現行の最低対応版](../../../Package.swift)はmacOS 14.0。[Bloodの対象OS](https://github.com/anomalyco/blood/blob/v0.0.26/docs/targets.md)と[既定値](https://github.com/anomalyco/blood/blob/v0.0.26/docs/blood-defaults.md#macos-version)を確認し、静的ライブラリを生成して `otool -l` の `minos` を検査した。既定は15.0で、`MACOSX_DEPLOYMENT_TARGET` に14.4未満を指定すると既定値に戻る。実測でも指定なしと14.0指定で21オブジェクトすべてが15.0、14.4指定ではすべて14.4だった。別に14.0を指定したC、C++、Rust、Zigの試作オブジェクトは各14.0。これらは生成物の情報で、旧OSでの実行やアプリ配布の証明を含まない。

**Bloodは研究用に残し、本番での組み込みは見送る。** 現行の対象OS全域、配布物の再現性、互換性、[所有権検査の既知の制約](https://github.com/anomalyco/blood/blob/v0.0.26/.github/SECURITY.md)、異常終了・トラップ時の停止、長期保守を確認する。最低対応版を候補言語だけのために変更しない。独立製品の別の対象環境では、そこでの配布条件と処理負荷で改めて評価する。

## 候補の使い分けと再評価

| 候補 | 現時点の扱いと次の確認 |
| --- | --- |
| Swift、[C++連携](https://www.swift.org/documentation/cxx-interop/)、C | ホストとv1の参照はSwiftを継続。C ABIは所有権が明確で範囲の小さい計算の比較に使用。C++の探索・推論は実データ規模で変換と配布の負担を回収できる場合に再評価する。 |
| [Rust](https://doc.rust-lang.org/nomicon/ffi.html)、[Zig](https://ziglang.org/documentation/0.15.2/) | 移植可能な処理の研究に継続利用。型付きの入力からの変換、割当、エラー伝達、スレッドと所有権の条件を含めて測る。ホストの全製品に共通依存を追加しない。 |
| [MoonBit](https://docs.moonbitlang.com/en/latest/language/ffi.html)・Wasm | 持ち運べる技能や語彙拡張を複数の利用先で必要とする場合の候補。許可するインポート、メモリ・実行時間上限、中断、起動費を同一条件で検査できるまで保留。 |
| [Lean](https://lean-lang.org/doc/reference/latest/) | 失効後の許可禁止、結果不明からの直接再送禁止、判定の排他性を小さなモデルで検証する候補。同じ履歴で実装と対応付ける。有限入力の列挙を形式証明に数えない。 |
| [Bend 2](https://github.com/bendlang/bend) | 独立した探索や評価をまとめて実行する場合の候補。順序、予算での打切り、集約結果の決定性を維持して転送・同期費を回収できるまで保留。 |
| Python、[TypeScript](https://www.typescriptlang.org/docs/handbook/2/basic-types.html) | Pythonは比較・集計、TypeScriptは利用者側の契約確認に採用。SDK配布やSuisui実行時の依存追加は行わない。 |

初回の対象外だった3言語は[第2回の実測と形式検査](language-trials.md)を参照。製品別の実測範囲は各設計書を優先する。QZT、Memory Pager、ORIGAMI、AegisVaultの実装選択にはこの結果を適用しない。

## 再現と限界

Apple M4、macOS 27.0 arm64、AC電源。Swift 6.4.4、Apple clang 21.0.0、Rust 1.96.0、Zig 0.15.2、Blood 0.0.26、Python 3.13.5、Node.js 24.22.1、TypeScript 5.8.3。並行作業のある開発機での合成試験。初回は各測定ループの最初の呼出しで、OSのコールドスタートではない。データの分布やキャッシュ、コンパイラの最適化と安全検査も影響する。大規模負荷、消費電力、端末差、実運用や世界最高性能は未検証。

Satechi上の保存先は `/Volumes/Satechi/Codex/Research/suisui-languages-20261230-zZAmpLd3/`。試作と再現手順は `probes/README.md`、集計は `results/`。入力の照合には `probes/INPUTS.sha256`、試作と集計の照合には `FILES.sha256` を使う。既存の結果に上書きせず新規の実験先で再現する。検証領域 `v-58fef905a44e4227` は一時ビルド専用。アプリと独立製品の配布物には研究用ツールチェーンを含めない。

- `results/summary.json` に固定値・中央値・範囲、`timings.json` に初回・定常p50/p95/p99・累計時間・プロセスRSS、`batch-0.csv` から `batch-4.csv` に全バッチ、`wire.json` に言語別の照合と反例、`targets.txt` に対象OSの確認を保存。
- [全件の取込規則](packaging-v1.md)を維持する。異種言語の本番採用ではSwiftファイルの一致だけで代替できないため、既存の固定値を残し、候補の版・コンパイラ・対象OS・依存・ライセンス・配布物の識別子を別途記録する。判断の再計算を省くには、代替の検証でも同じ誤受理を防げることを別途示す。

### 単体の測定記録

各製品の文書はそのリポジトリ内のパス。集計はSatechiの `/Volumes/Satechi/Codex/Research/<実験ID>/results/` に保存した。これらのローカル記録をビルドの前提にしない。

| 製品 | 比較の詳細 | 実験ID |
| --- | --- | --- |
| Yomikaji | `docs/references.md` | `yomikaji-lang-20261230-57d287f9516246b3` |
| ExecLatch | `docs/decision-study.md` | `execlatch-e5-20261230-v-7bc607676d7c46b3` |
| NemuOki | `docs/references.md` | `nemuoki-lang-20261230-3b79c31598db49d3` |
| SenseLint | `docs/references.md` | `senselint-lang-20261230-14b4baf9ad994499` |
| TokiGraph | `docs/language-study.md` | `suisui-lang-20261230-1244-tokigraph-85884958` |
| Mochiwaza | `docs/references.md` | `mochiwaza-suisui-lang-20261230-1244-93e348f7` |
| EriMichi | `docs/route-selection.md` | `erimichi-lang-20261230-1244-6a38fc39689a451f` |
| EvalFolio | `docs/references.md` | `evalfolio-lang-v-b8dc7ff6ff30430b` |
