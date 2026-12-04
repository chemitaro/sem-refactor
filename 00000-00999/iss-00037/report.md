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

## Verification

- 開始コミット `0c2e6b1ca1fa8a37800c232acf4075518c277b15` の指定9コマンドが合格。Python の全テストは 997 件成功、3 件スキップ。README の E2E は別実行で1件成功。ログは `.workbench/implement/iss-00037/baseline.log`。
- S-01 `e57e0bc34ff865188950bb4d07c9728a3893036b`。Red は `test_version` の終了コード 2 と、メタデータ欠落時の `PackageNotFoundError`。実装後に `uv run pytest -q tests/test_cli.py tests/test_docs.py::test_reference_matches_cli_help_and_errors` が 51 件成功。指定9コマンドのうち `CI=1 uv run pytest` 以外の8件が成功。全体テストの初回は `test_move_symbol_checks_ctime_after_planning[6.0]`、再実行は `test_rename_race_checks_ctime_even_when_mtime_was_restored` で、CLI を経由しない Node プロセスが15秒でタイムアウトし、どちらも 998 件成功、3 件スキップ、1 件失敗。前者は Node 24 の単独再実行では成功し、Node 26 で2件を選択した確認では再度タイムアウト。開始コミットに戻した Node 26 の同じ2件は成功したため、開始コミットでの失敗再現は未確認。作業ツリーの S-01 の差分は復元済み。ログは `.workbench/implement/iss-00037/s-01.log`、`s-01-pytest-retry.log`、`baseline-timeout-repro.log`。 実行中のホスト1分平均負荷は最大207。担当者の判断に基づき、Node 24.14.0 で失敗した2件を明示指定して `CI=1 uv run pytest -q` で再実行し、2件とも成功（28.91秒）を確認してコミットした。

- S-02 `793c9c8de33954749c26915606a8dc369e97afb8`。Red: 肥大・短縮の2件に `hash_mismatch` が返り、期待した `size_mismatch` と不一致。Green: `uv run pytest -q tests/test_apply.py tests/test_docs.py` は124件成功、1件は大文字小文字を区別しない一時ファイルシステムのためスキップ。肥大ケースの退避への読み込み要求合計が記録+1バイト以下で、失敗後は対象と退避の内容が保たれることを確認。ruff、pyright と指定9コマンドすべて成功。Python 1001件成功、3件スキップ、README E2E 1件成功。ログは `.workbench/implement/iss-00037/s-02.log`。

- S-03 `0ed26a22d106177ca0505f358ab2219b115fcec9`。Red: 計画・退避・作業ディレクトリで識別情報取得を失敗させると、3件とも空ディレクトリが残った。Green: `uv run pytest -q tests/test_state.py tests/test_apply.py tests/test_backend.py tests/test_preview.py` は既存の SIGINT・後片付けを含む288件成功、1件スキップ。3経路とも終了コード4と対象の不変を確認。ruff、pyright と指定9コマンドすべて成功。Python 1004件成功、3件スキップ、README E2E 1件成功。ログは `.workbench/implement/iss-00037/s-03.log`。

- S-04 `a00d3094898f59fe582b8acff6d8403c0ed53b69`。Red: `uv run pytest -q --tb=short tests/test_apply.py::test_replace_checks_temporary_immediately_before_replace` を各変異に実行し、毎回、終了コード1、2件失敗、2件成功。`recheck_parent` は一時ファイルを確保する前にも呼ばれるため、一時ファイルが存在する呼び出しでのみ注入した。変異別の失敗は、edit の直前照合を `verify_temporary` に差し替えた場合が `mtime-edit` と `size-edit`、restore_replaced の同じ差し替えが `mtime-restore_replaced` と `size-restore_replaced`、`st_size` を外した場合が `size-edit` と `size-restore_replaced`、`st_mtime_ns` を外した場合が `mtime-edit` と `mtime-restore_replaced`。変異ログは `.workbench/implement/iss-00037/mutation-*.log`。Green: 各変異を戻し、`src/sem_refactor/apply.py` に差分がないことを確認した上で `uv run pytest -q tests/test_apply.py` は新規4件を含む113件成功、1件スキップ。指定9コマンドすべて成功。Python 1008件成功、3件スキップ、README E2E 1件成功。ログは `.workbench/implement/iss-00037/s-04.log`。

- S-05 `2da016695325dc2beae7083501fccad3294303f4`。Red: 偽バックエンドの TMPDIR と cwd が不一致、TypeScript のタイムアウト後に外部 TMPDIR が空にならず、CLI の SIGKILL テストで状態ディレクトリ下に一時領域が出現しなかった。Green: `CI=1 uv run pytest -q tests/test_typescript_timeout.py` は SIGKILL とタイムアウトを含む4件成功、`CI=1 uv run pytest -q tests/test_backend.py tests/test_docs.py` は84件成功。別の作業ディレクトリが保持されることも確認。指定9コマンドすべて成功。Python 1011件成功、3件スキップ、README E2E 1件成功。ログは `.workbench/implement/iss-00037/s-05.log`。

- 最終 HEAD `2da016695325dc2beae7083501fccad3294303f4` で担当者指定の再実行を完了。Node 24.14.0 で `CI=1 uv run pytest` は1011件成功、3件スキップ。`SEM_REFACTOR_E2E=1 uv run pytest tests/e2e -v` は1件成功。ログは `.workbench/implement/iss-00037/final-pytest.log` と `final-e2e.log`。作業ツリーはクリーン。要件・設計と、S-01〜S-05 の status を除く計画がレビュー合格時の SHA-256 と一致。

## Residual Risks / Follow-ups

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）：round 2 で合格（2026-12-05）。P0〜P3 0。結果は worktree の `.workbench/spec-review/iss-00037/round-2.json`（`round-2.check.json` は exit 0）。
  - 経過：round 1 は合格（P0・P1 0、P2 2）。2件とも実装担当が止まる原因になるので直し（D-04 で更新してよい既存テスト2件を名指し、fstat の事前検査をやめる。D-05 の部品が `make_state_directory` を通して T-13 の注入点を保つ）、round 2 で同じレビュアーが確かめた。分析は `review-response.md`。
  - 固定（sha256）：requirement.cue `4746da46e392e5d502ee545851cccdcd4d61edc0eff761951b039c142ba194c4`、design.cue `60a91f8bcb66ccf74e0874d8d036fb65b849d272844071ad3198ce3622577b89`、plan.cue `1e9bb649a3be5e51a479b0fbe9592bc56daeaeb663a0c7ad16ca72ef3e679d59`。

## 逸脱と判断

- 保証レベルは standard のまま（requirement.cue の assurance.reason と decisions）。strict にすると coding-task の merge の規則でエージェントのマージができないため。
