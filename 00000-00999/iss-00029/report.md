---
種別: レポート（Issue）
ID: "iss-00029"
関連GitHub: ["#29"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

- S-01（5cd6559）: `SEM_REFACTOR_BACKEND_TIMEOUT_MS` による要求ごとの時間（残り＋1秒、なし・不正なら 100 秒）。S-02（a0654aa）: バンドルの指定子を構文木で集める vitest。S-03（07f9372）: 残る参照の検証（`MOVE_BREAKS_BARREL`、`BARREL_NOT_VERIFIED`）、表と文書。実装担当は codex / gpt-6.2-sol / medium（dispatch ctx_822120dcc7b1）。
- origin/main（iss-00028、9ae0eb3）を衝突なしで取り込み（c75b479）。合格のコミットは c75b479。PR #33（https://github.com/chemitaro/sem-refactor/pull/33）。

## Verification

- 最終品質ゲート（quality-gate-reviewer、Opus 5.5 / medium、7観点）: attempt 1（07f9372）pass、main の取り込みの後 attempt 2（c75b479）pass。どちらも P0〜P3 0、coverage complete。test_commands 9つすべて終了コード0（pytest 933 passed・1 skipped（外部インストールの E2E）、Vitest 140 passed、ビルドの一致、wheel の同梱）。closure はワークツリーの `.workbench/final-quality-gate/iss-00029-fqg1/closure.md`。

## Residual Risks / Follow-ups

- 既存の挙動（開始のコミット 20faa5c から）: CLI の締め切りでバックエンドが SIGKILL されると、TMPDIR に `sem-refactor-ts-*` の文脈のディレクトリが残ることがある（実装担当の実測、msg_3e930b998690）。統合核が片付けられる場所に TS の一時領域を置く案を、次の Issue の候補にする。
- 既知の限界（design D-01）: 同じファイルに書き換わる直接の import と barrel の名前空間の利用があると検出しない。README に記載。
- 新しいディレクトリの下への移動では TS2307・TS2792 を差から除く（design D-02）。

## モデルと推論

- タスク担当（仕様化・最終品質ゲート・PR）: Opus 5.5 / medium。統括（run_ba7f3dbc9ec4）が方針 §2 のタスク担当 × standard で起動。
- 実装担当: codex / gpt-6.2-sol / medium（plan.cue の execution.sessions.impl）。

## 逸脱と判断

- 実装担当の判断: README の既知の制限に D-01 の既知の限界を足した（仕様レビュー round 2・3 の P2、意味を保つ解釈）。既存の move-symbol のテストの tsserver の件数の期待を 2 から 4 にした（plan T-06）。
- 統括の回答（2026-12-04、msg_6f7890a86869）: `--timeout` は環境変数 `SEM_REFACTOR_BACKEND_TIMEOUT_MS` で渡す（案A）、`errors.py`・`backend.py` の HINTS・README の既知の制限の文の書き換えを iss-00029 の範囲に含める。
- README の 100 秒の文と複数行の import の検査の文（285〜287 行付近）も、この Issue で古くなるので同じく書き換える（design D-05）。

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）: round 1 は合格（P0・P1 0、P2 1：残る参照の定義が通常の移動のほぼすべてに当たる）。P2 が妥当なため、合格の後に design D-01 の絞り込み、requirement R-01 の受け入れ、plan T-06 を直し、同じレビュアーで round 2 を行った（review-response はワークツリーの `.workbench/spec-review/iss-00029/review-response.md`）。
- round 2 で合格（2026-12-04、P0・P1 0、P2 1：D-01 の既知の限界（同じファイルに直接の import と barrel の名前空間の利用がある場合）が README と requirement に表れていない。実装で README の文にこの限界を足す（意味を保つ解釈））。結果はワークツリーの `.workbench/spec-review/iss-00029/round-2.json`（`round-2.check.json` は status pass）。開始のコミット 20faa5c。
- 固定（sha256、手順の status がすべて todo の状態）: requirement.cue `681206b89fc1a94064bcb83898704ce9a3494f2cdedd657e13a1588a0247275a`、design.cue `72fa0df18818bbe4bc90f519db17839807d7ee04b5f67a972df44a4e319d8f10`、plan.cue `0e416463d80dbd2f75069605e958488a3b20cb75b974217e4172a168c5abdc06`。
- 仕様の変更（2026-12-04、実装担当の S-01 の後の問い msg_62a1d4587f9d）: (1) symbol の fixture は D-01 の (b) に当たり検証の tsserver が増えるので、既存の `assert_tsservers_stopped` の件数の期待だけを新しい数に合わせる（plan T-06）。(2) 新しいディレクトリの下の新しいファイルへの移動で TS2307 が誤って出る（TS 5.5.4・5.9.3・6.0.3 で実測）ので、移動先が新しいファイルのときは TS2307・TS2792 を差から除く（design D-02）。手順の割り当てとセッションの値は変えていない。
  - 再レビュー（同じ spec-reviewer、round 3、round-3.json）で合格（P0・P1 0、P2 1：round 2 と同じ既知の限界の P2）。`round-3.check.json` は status pass、固定のコミット 5cd6559（S-01 の実装。レビューの間に実装担当の未追跡のファイルが1つあったが、文書は sha256 で固定し変わっていない）。
  - 固定（sha256、手順の status がすべて todo の状態）: requirement.cue `681206b89fc1a94064bcb83898704ce9a3494f2cdedd657e13a1588a0247275a`、design.cue `59fb932b6f73452d800603a6d9fd7ada1826ecac987a802cf09f9bc44a933ba9`、plan.cue `9d297f18fed8e5bc4bb3fbc17bfce925fd8755959bf7dd3515272553caa2b7c2`。
- PR #33 の CI: run 47365676754（head c75b479）で checks（ubuntu/macos × Python 3.11/3.14）4つと e2e（ubuntu/macos）2つの6ジョブすべて success。observer は OBSERVED_CI_PASS、merge_readiness READY（2026-12-04T15:38Z 観測）。
- 統括の指示（2026-12-04、dispatch ctx_c0a61e1e59a3）で origin/main（iss-00030、PR #32、dba2d40）を取り込んだ（衝突なし、4c1d8b2）。最終品質ゲートの attempt 3（4c1d8b2）で主レビュー pass（P0〜P3 0）、test_commands 9つすべて0（pytest 951 passed・2 skipped、Vitest 140 passed）。closure.md を 4c1d8b2 に合わせた。
- PR #33 の CI: run 47369054177（head 4c1d8b2）で6ジョブすべて success。observer は OBSERVED_CI_PASS、merge_readiness READY（2026-12-04T15:57Z 観測）。最初の observer は GitHub の head の反映の前に HEAD_CHANGED で止まり、反映を確かめてからやり直した。
