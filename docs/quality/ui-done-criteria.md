# UI 完了条件

UI の完了は画面が表示されることではない。変更した user-visible contract に
対応する既存ゲートが通り、必要な人手確認が記録されて初めて完了とする。
source-only test、runtime、visual、手動確認は互いの代替ではない。
`./script/check_security_regressions.sh` が失敗した状態も完了扱いにしない。

## 開発時の撮影範囲

- 画面の見た目を変えた開発時に、変更した画面の該当領域だけを一度撮る。
  対象の画面、状態、言語、テーマ、変更内容と画像の保存先を検証記録に残す。
  その領域に次の変更があるまで撮り直さない。別箇所の変更、再テスト、
  マージ、監査記録の期限切れを撮り直しの理由にしない。
- 全画面の一括撮影、ウインドウ全体を撮ってからの切り抜き、対象外の画面や
  状態の撮影は行わない。対象を指定できない場合は撮影を止め、実行可能な
  非撮影の検査を続ける。未検証の項目と理由を記録する。
- 以下の表は各ゲートの証跡要件を示す。現行の `ui-visual`、`ui-runtime`、
  `./ci/run-all.sh`、撮影用の `--doctor` は範囲外の撮影を含むため、
  開発時にそのまま実行しない。過去の画像や部分画像で live AX 監査の合格を
  代用せず、基準画像や監査時刻も書き換えない。

## 変更別の必須証跡

| 変更範囲 | 必須の既存コマンドまたは証跡 | 完了条件 |
| --- | --- | --- |
| 通常導線、起動、CRUD、状態遷移 | `./script/build_and_run.sh --verify`、`./scripts/ci.sh ui-runtime` | exact PID の通常 route で対象操作と画面が通る。 |
| button、keyboard、focus、AX label / hint / identifier | `./script/check_accessibility_preflight.sh --source-only`、`./script/check_pseudo_voiceover_paths.sh --swift-test`、必要時 `./script/check_accessibility_preflight.sh --runtime` | source と runtime の両方で到達可能で、既存 focus path を壊さない。 |
| 文言、日付表示、locale 依存のレイアウト | `swift test --filter PublicBrandSurfaceTests`、必要時 `swift test --filter ProjectBoardMetadataLayoutSourceTests`、`./scripts/ci.sh ui-visual` | `en-US` と `ja-JP` の独立 capture が通り、片方の locale をもう片方の根拠にしない。 |
| 色、余白、階層、画面状態、theme | `./scripts/ci.sh ui-visual` | live AX frame audit と raster baseline が通る。baseline 更新は `docs/quality/visual-baselines.md` の意図的な update flow に従い、差分の製品理由をレビューできる形で残す。 |
| sidebar、toolbar、detail、inspector、window サイズ、表示モード | `./script/check_layout_stability_smoke.sh`、`./script/check_project_board_header_layout_smoke.sh`、または両方を完全実行する `SUISUI_CI_COMPLETE_RUNTIME=1 ./scripts/ci.sh ui-runtime` | overlap、clipping、frame jump を許容せず、ADR 0009 の同期 mutation 契約を守る。 |
| 起動、large board、検索、queue、同期など性能影響 | `./scripts/ci.sh ui-performance`、規模依存なら `./script/check_performance_stress_suite.sh` | `docs/quality/performance-budget.md` の既存 budget を超えない。budget を緩めて失敗を隠さない。 |
| release candidate の操作感、VoiceOver の読み上げ、keyboard traversal | 実機の手動 VoiceOver pass と `docs/release/evidence/accessibility-voiceover.md`。記録には `./script/create_voiceover_evidence.sh --passed ... --confirm-manual-voiceover-pass` を使う。 | 実際の reviewer が pass を確認する。自動出力、過去の証跡、または screenshot だけで手動確認済みにしない。 |

release evidence と baseline の要件は `docs/quality/visual-baselines.md` に従う。
撮影範囲を守ったまま要件を満たせない場合は、証跡の更新を保留する。

## fail-closed と完全検証

次のいずれかなら「該当なし」や狭い test selector で完了にしない。

- 変更影響を安全に説明できない、rename / delete / 共通 script / build / DB /
  security 境界を含む。
- selector が空、未知、不正、実行 0 件、または解析に失敗した。
- runtime AX marker、画面 selector、capture target、または required locale が
  取得できない。
- visual / VoiceOver の証跡が現在の source、locale、route、または release
  candidate に対して stale である。

完全検証の入口は次のコマンド。撮影範囲の制約や GUI / Accessibility capability
の不足で UI lane を実行できない場合は、非 UI の `./ci/run-full.sh` を実行し、
UI lane は blocker として記録する。

```bash
./ci/run-all.sh
```

GitHub-hosted macOSの1024x676 UI laneは短縮証跡であり、wide layoutを含む完全検証の代替にはしない。

`docs/quality/selective-ci.md` の原則どおり、明示的な安全判定がある時だけ
selective validation を使う。失敗・手動レビューの所見は
`docs/quality/manual-to-automated-regression.md` に従い、次回を防ぐ source、
runtime、visual、または focused test へ接続してから閉じる。
