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

## Verification

## Residual Risks / Follow-ups

## モデルと推論

- タスク担当（仕様化・最終品質ゲート・PR）: Opus 5.5 / medium。統括（run_ba7f3dbc9ec4）が方針 §2 のタスク担当 × standard で起動。
- 実装担当: codex / gpt-6.2-sol / medium（plan.cue の execution.sessions.impl）。

## 逸脱と判断

- 統括の回答（2026-12-04、msg_6f7890a86869）: `--timeout` は環境変数 `SEM_REFACTOR_BACKEND_TIMEOUT_MS` で渡す（案A）、`errors.py`・`backend.py` の HINTS・README の既知の制限の文の書き換えを iss-00029 の範囲に含める。
- README の 100 秒の文と複数行の import の検査の文（285〜287 行付近）も、この Issue で古くなるので同じく書き換える（design D-05）。

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）: round 1 は合格（P0・P1 0、P2 1：残る参照の定義が通常の移動のほぼすべてに当たる）。P2 が妥当なため、合格の後に design D-01 の絞り込み、requirement R-01 の受け入れ、plan T-06 を直し、同じレビュアーで round 2 を行った（review-response はワークツリーの `.workbench/spec-review/iss-00029/review-response.md`）。
- round 2 で合格（2026-12-04、P0・P1 0、P2 1：D-01 の既知の限界（同じファイルに直接の import と barrel の名前空間の利用がある場合）が README と requirement に表れていない。実装で README の文にこの限界を足す（意味を保つ解釈））。結果はワークツリーの `.workbench/spec-review/iss-00029/round-2.json`（`round-2.check.json` は status pass）。開始のコミット 20faa5c。
- 固定（sha256、手順の status がすべて todo の状態）: requirement.cue `681206b89fc1a94064bcb83898704ce9a3494f2cdedd657e13a1588a0247275a`、design.cue `72fa0df18818bbe4bc90f519db17839807d7ee04b5f67a972df44a4e319d8f10`、plan.cue `0e416463d80dbd2f75069605e958488a3b20cb75b974217e4172a168c5abdc06`。
- 仕様の変更（2026-12-04、実装担当の S-01 の後の問い msg_62a1d4587f9d）: (1) symbol の fixture は D-01 の (b) に当たり検証の tsserver が増えるので、既存の `assert_tsservers_stopped` の件数の期待だけを新しい数に合わせる（plan T-06）。(2) 新しいディレクトリの下の新しいファイルへの移動で TS2307 が誤って出る（TS 5.5.4・5.9.3・6.0.3 で実測）ので、移動先が新しいファイルのときは TS2307・TS2792 を差から除く（design D-02）。手順の割り当てとセッションの値は変えていない。
  - 再レビュー（同じ spec-reviewer、round 3、round-3.json）で合格（P0・P1 0、P2 1：round 2 と同じ既知の限界の P2）。`round-3.check.json` は status pass、固定のコミット 5cd6559（S-01 の実装。レビューの間に実装担当の未追跡のファイルが1つあったが、文書は sha256 で固定し変わっていない）。
  - 固定（sha256、手順の status がすべて todo の状態）: requirement.cue `681206b89fc1a94064bcb83898704ce9a3494f2cdedd657e13a1588a0247275a`、design.cue `59fb932b6f73452d800603a6d9fd7ada1826ecac987a802cf09f9bc44a933ba9`、plan.cue `9d297f18fed8e5bc4bb3fbc17bfce925fd8755959bf7dd3515272553caa2b7c2`。
