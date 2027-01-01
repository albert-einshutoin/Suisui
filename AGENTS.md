# Suisui の Codex 開発入口

このファイルはリポジトリ固有の作業入口であり、検証フレームワークの
複製ではない。実装前に変更範囲を確認し、既存の契約とコマンドを使う。

## 最初に読むもの

| 判断したいこと | 正本 |
| --- | --- |
| レイヤー境界・依存方向 | `ARCHITECTURE.md`、`docs/architecture/domain-boundaries.md` |
| 独立8製品の担当・連携と現在地 | [統合設計](docs/architecture/products/README.md) → 該当製品の設計書 → [v1 契約](contracts/README.md) |
| 既存の設計判断 | `docs/adr/` |
| UI の完了条件 | `docs/quality/ui-done-criteria.md` |
| AX・Visual の詳細契約 | `docs/quality/accessibility-focus-paths.md`、`docs/quality/visual-baselines.md` |
| 影響分析と全件フォールバック | `docs/quality/selective-ci.md` |
| セキュリティ境界 | `docs/release/privacy-security.md`、`./script/check_security_regressions.sh` |

## 8製品の相談を再開するとき

- 目的・分担・回答済みの方針は統合設計から引き継ぐ。製品ごとの設計書の冒頭で現行動作と検討案を分け、必要な箇所だけ実装・適合例と照合する。前のチャットを開くことを前提にしない。
- 既定の挙動や資料から分かることは答えを示す。技術比較は仮説と検証方法を提案し、本人に実装方式を選ばせない。新しい権限、本人の優先順位、取り消せない変更など、今の依頼を左右する未決事項が残るときだけ、具体例と推奨案を添えて一度に一問に絞る。
- 提案を合意扱いしない。設計書の更新時は採用した判断と理由を残し、解消した論点を外す。製品内の判断は当該製品、連携条件はこのリポジトリに記録する。
- 各製品が実装・契約・研究記録の正本。Suisuiの取込版を単独で改変せず、[固定版の照合と交換試験](docs/architecture/products/packaging-v1.md)を使う。研究の採否は[資料索引](docs/architecture/references/README.md)から該当製品をたどり、根拠・反例・次の判定条件を引き継ぐ。

## 実装と検証

- Ponytail の最小実装を守る。既存の型、テスト、script、証跡を再利用し、
  要求されない抽象化・依存・別の quality runner を追加しない。
- TDD では、変更に最も近い失敗するテストまたは再現を先に置き、修正後に
  そのテストを実行する。影響を安全に限定できない場合は全件へ拡張する。
- 基本ゲートは `./scripts/ci.sh swiftpm`、`./script/build_and_run.sh --verify`、
  `./script/check_security_regressions.sh`。UI は
  `docs/quality/ui-done-criteria.md` の該当レーンを追加する。
- UI、永続化、権限、外部実行、秘密情報の変更は、境界をまたぐ前に
  `docs/architecture/domain-boundaries.md` を確認する。秘密値をログ、fixture、
  screenshot、コミットへ入れない。
- 意図、制約、または効率上の理由がコードだけから分からない business logic
  には、理由と安全上の境界を短いコメントで残す。
- 他者の未コミット変更や `outputs/` を revert・削除しない。担当外の差分は
  保持し、変更ファイルと実行コマンドを報告する。

## Subagent のモデル分担

- 設計、難しいバグ、セキュリティ、DB 変更、最終レビューは Sol xhigh/max。
- 通常の機能実装とリファクタリングは Terra high/xhigh。
- 探索、定型修正、テスト、ドキュメントは Luna high/max。
- 指定モデルが利用できない場合は黙って代替せず、利用可否と未実行の担当を報告する。

## CI コマンド契約

| 目的 | コマンド |
| --- | --- |
| 完全検証（`ci`） | `./ci/run-all.sh` |
| 非 UI の完全検証 | `./ci/run-full.sh` |
| PR の変更影響検証（`ci-pr`） | `./ci/run-pr-ci.sh --base-revision origin/main --head-revision HEAD` |
| 計画確認（`ci-plan`） | `python3 ci/impact/analyze.py --repo . --base-revision origin/main --head-revision HEAD --config ci/config/impact.json --output .tmp/ci-impact/test-plan.json` |
| 選択runner の対象検証 | `python3 -m unittest discover -s ci/tests -p test_execution.py -v` |
| impact planner の検証 | `python3 -m unittest discover -s ci/tests -v` |
| Actions ローカル確認（`ci-act`） | 非対応。macOS hosted runner 固有のため GitHub Actions を正とする |
| セキュリティ | `./script/check_security_regressions.sh` |
| UI・AX | `./scripts/ci.sh ui-runtime`（撮影なし） |
| 保存済み画像 | `./scripts/ci.sh ui-visual`（読取専用。新規撮影・新旧比較なし） |

CI は撮影しない。開発時の撮影は [UI 完了条件](docs/quality/ui-done-criteria.md) の変更箇所だけを一度。再実行やマージ、証跡の期限切れで撮り直さない。

- `ci` は常に完全検証とし、変更範囲へ限定するのは `ci-pr` だけにする。
- `ci-pr` は判定失敗、未知パス、対象 0 件、delete、旧新 path を安全に解析
  できない rename/copy、CI・依存・build、security、DB・schema、public API・
  共有基盤の変更を完全検証へ昇格する。
- 完全検証 runner は impact planner とその設定に依存させない。選択テストの
  失敗はそのまま失敗とし、完全検証の成功で上書きしない。
- `act` は Linux 互換 workflow のローカル確認に限る。macOS runner、署名、
  notarization、Keychain、secret を含む完了判定は hosted CI を正とする。
