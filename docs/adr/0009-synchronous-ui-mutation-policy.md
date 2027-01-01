# ADR 0009: Synchronous UI Mutation Policy

Date: 2026-06-23
Updated: 2027-01-01（サイドバーと toolbar 補正 bridge の撤去に合わせ、遅延の例外をなくした）
Status: Accepted

## Context

Suisui の Project Board は SwiftUI の toolbar、場所の切り替え、会話パネル、inspector、theme switching、project selection が同じ画面で同時に動く。状態変更の直後に state mutation、layout pass、animation、view update が別タイミングで走ると、最終状態は正しくても一瞬だけ画面がずれる。

Phase 14 の layout stability smoke は `t=0ms` の即時サンプルも見るため、遅延補正で最終状態だけ合わせる実装はプロダクト品質として扱わない。UI PR で判断を迷わないように、同期扱いにする操作と、例外的に遅延してよい境界を ADR と source invariant で固定する。

## Decision

Layout-sensitive operation は、ユーザー操作と同じ同期境界で state / AppKit object mutation を完了させる。SwiftUI hosted view tree 全体の size fitting は重いため、同期境界では dirty mark に留める。

- 会話パネルの開閉で動かすのはパネル自身だけにする。隣の作業画面の幅は `.transaction(value:)` で animation を外し、即座に最終幅へ変える。
- toolbar の項目は SwiftUI の宣言だけで組み、AppKit から足したり並べ替えたりしない。`ProjectBoardWindowBridge` が触るのは、題名を隠すことと記号だけの表示にすることの二つに限る。`layoutSubtreeIfNeeded` と `displayIfNeeded` は呼ばない。packaged app の起動時に画面全体の size fitting が main thread を占有した記録があるため。
- theme switching は Settings の state と persisted preference の更新に限定し、layout correction のための timer を置かない。
- inspector open/close は binding の同期更新として扱い、開閉直後の位置補正を遅延しない。
- project selection は detail source の切替として同期更新し、header / detail / inspector frame を runtime smoke で検証する。

禁止 pattern:

- UI layout correction のために `DispatchQueue.main.asyncAfter` を追加する。
- UI layout correction のために `Timer` retry を追加する。
- layout-sensitive state mutation を `withAnimation`、暗黙 animation、または animation が有効な広い transaction に含める。
- AppKit interop を View 全体へ散らし、どの bridge が layout pass を持つか分からない状態にする。

遅延の例外はない。以前は初期 toolbar の attachment gap に限り `layout-attachment-delay:` 付きの遅延を2か所許していたが、サイドバーと toolbar の補正 bridge ごとなくなった。`AppExperienceSourceTests` が View 内の件数を0に固定する。

SwiftUI state mutationは最小scopeのtransactionに閉じる。AppKit interopはProjectBoardWindowBridge（`ProjectBoardPlatformPresentation.swift`）のような局所 bridge に置き、View tree の通常 rendering と責務を混ぜない。

## Options Considered

### Ban Every Asynchronous UI Callback

- Pros: ルールが単純で、遅延補正が増えにくい。
- Cons: 採用当時は、AppKit toolbar を後から組み替えていたため初期 attachment gap を表現できなかった。組み替えをやめた現在は、この案が実際の方針である（焦点移動のための `DispatchQueue.main.async` は layout 補正ではないので対象外）。

### Allow Delayed Correction With Runtime Smoke

- Pros: 実装は速い。
- Cons: 最終状態だけ合う実装を許し、`t=0ms` の崩れを再発させる。PR review で同じ判断を繰り返す。

### Synchronous By Default With Marked Attachment Exceptions（当初の採用案。例外が不要になり終了）

- Pros: ユーザー操作直後の崩れを防ぎつつ、SwiftUI / AppKit の初期 attachment gap だけを明示的に扱える。source invariant と runtime smoke の責務が一致する。
- Cons: 例外コメントとテスト更新が必要で、UI bridge 変更時のレビュー負荷が少し上がる。

## Consequences

- Positive: 新しいUI PRが同期/非同期の判断基準を参照できる。
- Positive: 遅延補正が便利な逃げ道として増えない。
- Positive: Layout stability smokeとsource invariantが同じpolicyを守る。
- Negative: 遅延が本当に必要な AppKit 境界が将来見つかった場合は、このADRを改めてから追加する必要がある。
- Follow-up: P14-007 以降の寸法/overlap guard でも、このADRを参照して magic delay ではなく frame rule と runtime evidence で検出する。

## Links

- Related task: tasks/Phase14-QualityRegressionHardening.md
- Related implementation: Sources/SuisuiApp/Views/ProjectBoardPlatformPresentation.swift
- Related tests: Tests/SuisuiCoreTests/AppExperienceSourceTests.swift
- Related runtime smoke: script/check_layout_stability_smoke.sh
- Related runtime smoke: script/check_project_board_header_layout_smoke.sh
