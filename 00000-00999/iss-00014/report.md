---
種別: レポート（Issue）
ID: "iss-00014"
関連GitHub: ["#14"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

- 同梱の Agent Skill `skills/semantic-refactoring/`（`SKILL.md` と POSIX sh のラッパー `scripts/sem-refactor`、Git のモード 100755）を加えた。SKILL.md はプレビュー → 要約の確認 → `apply` → 対象の言語の検証 → `rg` の確認の手順、誤りの code ごとの次の行動、handoff 4 の死角を指示する。
- `src/sem_refactor/skill_installer.py` と CLI の `install-skill`（`--target`、`--dry-run`、`--force`、`--json`）を加えた。記録 `.sem-refactor-skill.json` とハッシュで分類し、衝突は `SKILL_CONFLICT`、安全でない導入先は `SKILL_TARGET_UNSAFE`、`--force` の入れ子は `STATE_DIR_INSIDE_TARGET` で止まり、更新はディレクトリごとの入れ替え（全か無か）で行う。
- `pyproject.toml` の force-include で wheel の `sem_refactor/_skill/semantic-refactoring/` に同梱し、ソースの木からの実行でも同じ部品で読む。README の開発の節に試し方を足した。
- 実装: S-01 はタスク担当（Opus 5.5 / medium、方針 §2 の文書の規則）、0cc5b50。S-02〜S-04 は Codex gpt-6.2-sol / medium（dispatch ctx_d05123ada700）、67f22b9、bb6154f、708edda。

### 逸脱と判断

- 実装担当の問い（S-02 の後）に、仕様の意味を保つ解釈として答えた（仕様は変えていない）: (1) 記録のパスがディレクトリなら形の衝突 `.sem-refactor-skill.json/` と警告 `SKILL_RECORD_INVALID`、`--force` で木ごと退避。(2) 2つ目の改名と戻しが両方失敗したら、一時ディレクトリを消し、旧版を `.semantic-refactoring.old-*` に残して `SKILL_TARGET_UNSAFE`（reason `restore_failed`、details に `old_path`、`errno`）。テストは `test_force_backs_up_conflict_files_and_directory_trees[record_directory]` と `test_rollback_keeps_old_copy_and_concurrent_dest_when_restore_fails`。
- 仕様の合格の後に plan.cue で変えたのは手順の `status` だけ。

## Verification

- 最終品質ゲート（キャンペーン `iss-00014-fqg1`、start 7ae5784、standard、second_opinion none）は attempt 1 で合格。合格したコミットは 708edda089b3ae39064cc0c7b051804f76b80d0d。closure は worktree の `.workbench/final-quality-gate/iss-00014-fqg1/closure.md`。主レビュー（quality-gate-reviewer、Opus 5.5 / medium）は pass、coverage complete、P0〜P2 0、P3 1（FQG-001）。
- PR #18（https://github.com/chemitaro/sem-refactor/pull/18）の CI：run 47289907587（pull_request、head 708edda）で ubuntu-latest・macos-latest × Python 3.11・3.14 の4ジョブがすべて success。GitHub は MERGEABLE・CLEAN（2026-12-04T07:32Z 観測）。
- 708edda で test_commands の6つが終了コード0（pytest 445 件成功）。テストは HOME、SEM_REFACTOR_STATE_DIR、導入先を一時ディレクトリにだけ置く。

## Residual Risks / Follow-ups

- FQG-001（P3）: `--force` の状態ディレクトリと導入先の入れ子の検査が、大文字小文字を区別しないファイルシステムの別名の表記を見逃しうる（設定としてまれ）。
- 手元の macOS の Homebrew の node が壊れていて（libsimdjson がない）、`uv run pyright` は nodenv の node で実行した。リポジトリの問題ではない。
- `.claude/skills` へのリンクと README の導入の節、外部インストールからの端から端の確認は iss-00015。

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）：round 3 で合格（2026-12-04）。P0〜P3 0。結果は worktree の `.workbench/spec-review/iss-00014/round-3.json`（`round-3.check.json` は status pass）。分析と直しの記録は `review-response.md`。
  - 経過：round 1 不合格（P1 1、P2 3、P3 1。すべて直した）、round 2 合格（P2 1。直した）、round 3 合格。
  - 固定（sha256）：requirement.cue `9bf25917273d87b49c0a85c237f2eb2e45813bf85841a045787d090c521a7626`、design.cue `5c623084d1631f659fc36caccd478919c52e2ac370745dd5b67a90e1893d0ecc`、plan.cue `c9d2346304404861b5e88c9621725509836c9ff98014fd7f6b8970eb37f55c32`。
