---
種別: レポート（Issue）
ID: "iss-00037"
関連GitHub: ["#37"]
最終更新: "2026-12-05"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

- epic-00026 の R-17（`--version`）、R-18（README と Skill の `BACKUP_CORRUPT`）、R-19（置き換え直前の照合の退行テスト、退避の読み込みの大きさの上限、作成直後の控えの失敗の片付け、バックエンドの TMPDIR）を実装した。R-20 は統括が行う。
- コミット: S-01 e57e0bc、S-02 793c9c8、S-03 0ed26a2、S-04 a00d309、S-05 2da0166（実装担当、Codex GPT-6.2 Sol / medium、dispatch ctx_c2629db5680a）、S-06 b1fbd21（タスク担当）、origin/main 3e7cac7 の取り込み 58bb876（衝突なし）。

## Verification

- 開始コミット `0c2e6b1ca1fa8a37800c232acf4075518c277b15` の指定9コマンドが合格。Python の全テストは 997 件成功、3 件スキップ。README の E2E は別実行で1件成功。ログは `.workbench/implement/iss-00037/baseline.log`。
- S-01 `e57e0bc34ff865188950bb4d07c9728a3893036b`。Red は `test_version` の終了コード 2 と、メタデータ欠落時の `PackageNotFoundError`。実装後に `uv run pytest -q tests/test_cli.py tests/test_docs.py::test_reference_matches_cli_help_and_errors` が 51 件成功。指定9コマンドのうち `CI=1 uv run pytest` 以外の8件が成功。全体テストの初回は `test_move_symbol_checks_ctime_after_planning[6.0]`、再実行は `test_rename_race_checks_ctime_even_when_mtime_was_restored` で、CLI を経由しない Node プロセスが15秒でタイムアウトし、どちらも 998 件成功、3 件スキップ、1 件失敗。前者は Node 24 の単独再実行では成功し、Node 26 で2件を選択した確認では再度タイムアウト。開始コミットに戻した Node 26 の同じ2件は成功したため、開始コミットでの失敗再現は未確認。作業ツリーの S-01 の差分は復元済み。ログは `.workbench/implement/iss-00037/s-01.log`、`s-01-pytest-retry.log`、`baseline-timeout-repro.log`。 実行中のホスト1分平均負荷は最大207。担当者の判断に基づき、Node 24.14.0 で失敗した2件を明示指定して `CI=1 uv run pytest -q` で再実行し、2件とも成功（28.91秒）を確認してコミットした。

- S-02 `793c9c8de33954749c26915606a8dc369e97afb8`。Red: 肥大・短縮の2件に `hash_mismatch` が返り、期待した `size_mismatch` と不一致。Green: `uv run pytest -q tests/test_apply.py tests/test_docs.py` は124件成功、1件は大文字小文字を区別しない一時ファイルシステムのためスキップ。肥大ケースの退避への読み込み要求合計が記録+1バイト以下で、失敗後は対象と退避の内容が保たれることを確認。ruff、pyright と指定9コマンドすべて成功。Python 1001件成功、3件スキップ、README E2E 1件成功。ログは `.workbench/implement/iss-00037/s-02.log`。

- S-03 `0ed26a22d106177ca0505f358ab2219b115fcec9`。Red: 計画・退避・作業ディレクトリで識別情報取得を失敗させると、3件とも空ディレクトリが残った。Green: `uv run pytest -q tests/test_state.py tests/test_apply.py tests/test_backend.py tests/test_preview.py` は既存の SIGINT・後片付けを含む288件成功、1件スキップ。3経路とも終了コード4と対象の不変を確認。ruff、pyright と指定9コマンドすべて成功。Python 1004件成功、3件スキップ、README E2E 1件成功。ログは `.workbench/implement/iss-00037/s-03.log`。

- S-04 `a00d3094898f59fe582b8acff6d8403c0ed53b69`。Red: `uv run pytest -q --tb=short tests/test_apply.py::test_replace_checks_temporary_immediately_before_replace` を各変異に実行し、毎回、終了コード1、2件失敗、2件成功。`recheck_parent` は一時ファイルを確保する前にも呼ばれるため、一時ファイルが存在する呼び出しでのみ注入した。変異別の失敗は、edit の直前照合を `verify_temporary` に差し替えた場合が `mtime-edit` と `size-edit`、restore_replaced の同じ差し替えが `mtime-restore_replaced` と `size-restore_replaced`、`st_size` を外した場合が `size-edit` と `size-restore_replaced`、`st_mtime_ns` を外した場合が `mtime-edit` と `mtime-restore_replaced`。変異ログは `.workbench/implement/iss-00037/mutation-*.log`。Green: 各変異を戻し、`src/sem_refactor/apply.py` に差分がないことを確認した上で `uv run pytest -q tests/test_apply.py` は新規4件を含む113件成功、1件スキップ。指定9コマンドすべて成功。Python 1008件成功、3件スキップ、README E2E 1件成功。ログは `.workbench/implement/iss-00037/s-04.log`。

- S-05 `2da016695325dc2beae7083501fccad3294303f4`。Red: 偽バックエンドの TMPDIR と cwd が不一致、TypeScript のタイムアウト後に外部 TMPDIR が空にならず、CLI の SIGKILL テストで状態ディレクトリ下に一時領域が出現しなかった。Green: `CI=1 uv run pytest -q tests/test_typescript_timeout.py` は SIGKILL とタイムアウトを含む4件成功、`CI=1 uv run pytest -q tests/test_backend.py tests/test_docs.py` は84件成功。別の作業ディレクトリが保持されることも確認。指定9コマンドすべて成功。Python 1011件成功、3件スキップ、README E2E 1件成功。ログは `.workbench/implement/iss-00037/s-05.log`。

- 最終 HEAD `2da016695325dc2beae7083501fccad3294303f4` で担当者指定の再実行を完了。Node 24.14.0 で `CI=1 uv run pytest` は1011件成功、3件スキップ。`SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v` は1件成功。ログは `.workbench/implement/iss-00037/final-pytest.log` と `final-e2e.log`。作業ツリーはクリーン。要件・設計と、S-01〜S-05 の status を除く計画がレビュー合格時の SHA-256 と一致。

- S-06 `b1fbd21`。Red: `tests/test_docs.py::test_docs_explain_backup_corrupt` の2件が失敗（README と SKILL.md に行がない）。Green: `uv run pytest tests/test_docs.py tests/test_readme_e2e_support.py tests/test_skill_installer.py` は84件成功、1件スキップ。ruff・format・`git diff --check` が通過。

- PR #40（https://github.com/chemitaro/sem-refactor/pull/40）、head 58bb876。CI run 47403312049 の6つのジョブ（Linux・macOS × Python 3.11・3.14 の checks、Linux・macOS の e2e）がすべて success、mergeStateStatus CLEAN（github-pr-checks の observer exit 0、2026-12-04T19:05:54Z UTC）。

## Residual Risks / Follow-ups

- CLI そのものが SIGKILL で止まると、バックエンドの作業ディレクトリ（`sem-refactor-ts-*` を含む）が状態ディレクトリの `tmp/` に残りうる（requirement の excludes。システムの TMPDIR には残らない）。次の実行が片付ける仕組みは、必要なら次の Issue の候補。
- 控えの取得の失敗から `os.rmdir` までの窓に同じ名前へ別の空のディレクトリが置かれると、それを消しうる（design の risks。空のディレクトリだけ）。
- 高負荷（1分平均 200 超）のとき、既存の TypeScript の直接起動のテストが15秒の上限で時間切れになることがある（S-01 の記録）。

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）：round 2 で合格（2026-12-05）。P0〜P3 0。結果は worktree の `.workbench/spec-review/iss-00037/round-2.json`（`round-2.check.json` は exit 0）。
  - 経過：round 1 は合格（P0・P1 0、P2 2）。2件とも実装担当が止まる原因になるので直し（D-04 で更新してよい既存テスト2件を名指し、fstat の事前検査をやめる。D-05 の部品が `make_state_directory` を通して T-13 の注入点を保つ）、round 2 で同じレビュアーが確かめた。分析は `review-response.md`。
  - 固定（sha256）：requirement.cue `4746da46e392e5d502ee545851cccdcd4d61edc0eff761951b039c142ba194c4`、design.cue `60a91f8bcb66ccf74e0874d8d036fb65b849d272844071ad3198ce3622577b89`、plan.cue `1e9bb649a3be5e51a479b0fbe9592bc56daeaeb663a0c7ad16ca72ef3e679d59`。

- 最終品質ゲート iss-00037-fqg1：attempt 01 で合格（2026-12-05）。合格のコミットは 58bb876。主レビュー（quality-gate-reviewer、Opus 5.5 / medium）は pass、P0〜P3 0、coverage_complete。テストは全部 0（pytest 1084 passed・3 skipped、e2e 1 passed）。1回目のテストの列は pnpm の TTY の確認による機械的な失敗で、node_modules を整えて同じコミットでやり直した。記録は worktree の `.workbench/final-quality-gate/iss-00037-fqg1/closure.md`。

## 逸脱と判断

- S-01 の全体テストで、既存の TypeScript の直接起動のテストが高負荷で15秒の上限を超えた。S-01 は TypeScript の経路に触れないので、負荷による揺れとして扱い、個別の再実行の成功を確かめて進めた（タスク担当の回答 msg_9c6d3ed84c02）。最終品質ゲートの全体テストは通った。

- 保証レベルは standard のまま（requirement.cue の assurance.reason と decisions）。strict にすると coding-task の merge の規則でエージェントのマージができないため。
