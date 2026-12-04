---
種別: レポート（Epic）
ID: "epic-00026"
関連GitHub: ["#26"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

- iss-00027（PR #34、0c2e6b1）、iss-00028（PR #31、9ae0eb3）、iss-00029（PR #33、e7f5b30）、iss-00030（PR #32、dba2d40）を統括がマージし、各 Issue を閉じた。

## R-14 の手の確認（2026-12-05、統括）

導入: `uv tool install git+https://github.com/chemitaro/sem-refactor@0c2e6b1`（sem-refactor 0.1.0、Rope 1.16.0）、`sem-refactor install-skill`（`~/.agents/skills/semantic-refactoring/`）、README の手順で `~/.claude/skills/semantic-refactoring` へのリンク（Claude Code の Skill の一覧に `semantic-refactoring` が出ることを確かめた）、`doctor` はすべて ok。

Python（手で作った Git の小さなプロジェクト、`app/util.py` は UTF-8 BOM 付き）:
- rename-symbol `calc` → `calc_double`: 3ファイル。`calc_total` があっても LEFTOVER_REFERENCE は出ない（R-05）。BOM は残る（R-07）。apply 後、テスト・compileall が通り、`git status --ignored` は意図した変更だけ。
- move-symbol `helper` → 新しい `app/text.py`、move-file `app/services/orders.py` → `app/orders.py`: apply 後にテストが通る。
- プレビューの後に対象を変えると、apply は `PLAN_STALE` で何も書かずに止まる。
- NUL バイトを含むファイルは `UNSUPPORTED_SYNTAX`（終了コード 3、R-06）。
- 状態ディレクトリの `tmp/` は空のまま（R-02）。

TypeScript（TS 5.9.3、`export *` の barrel と複数行の import を含む）:
- rename-symbol `add` → `addNumbers`: 複数行の import と barrel 経由の import の両方が更新され、`tsc --noEmit` が通る。
- move-symbol で barrel 経由で使われる名前を移すと `MOVE_BREAKS_BARREL` で拒む（R-08）。barrel 経由で使われない名前の移動と move-file は apply 後に `tsc --noEmit` が通る。
- `--timeout 0.01` で `BACKEND_TIMEOUT`（終了コード 4、R-10）。TMPDIR に `sem-refactor-ts-*` は残らない。
- 対象に増えたファイルは意図した移動先だけ。

## Verification

- 各 PR の CI（6ジョブ）と FQG の closure.md の合格のコミットが PR の head と一致することを統括が確かめた。


## Residual Risks / Follow-ups

手の確認で見つけた見た目の不具合（コードは正しく、検査は通る）。後続の Issue で直す:
- Python の move-symbol: モジュールの docstring の後に import がないとき、docstring の後の2行の空行が消える。最後の定義を移すと、元のファイルの末尾に空行が残る。
- TypeScript の move-symbol: 新しいファイルの先頭に空行が入り、字下げがプロジェクト（2つの空白）ではなく4つの空白になる。元のファイルの末尾に空行が残る。
- `sem-refactor --version` がない（INVALID_ARGUMENT になる）。
- README と Skill に `BACKUP_CORRUPT`（終了コード 6）の説明がない（iss-00027 の提案）。
- iss-00027 の FQG の P2（置き換え直前の照合の退行テスト、肥大化した退避の MemoryError、作成直後の lstat の失敗での空ディレクトリ）と、iss-00029 の SIGKILL の後の TMPDIR の残り。
