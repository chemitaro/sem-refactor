---
種別: レポート（Issue）
ID: "iss-00010"
関連GitHub: ["#10"]
最終更新: "2026-12-04"
依存: ["requirement.cue", "design.cue", "plan.cue"]
---

# Result Summary

詳細: [Report Guide](../../../docs/authoring/report.md)

## Outcome

## Verification

## Residual Risks / Follow-ups

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）：round 3 で合格（2026-12-04）。P0〜P3 0。結果は worktree の `.workbench/spec-review/iss-00010/round-3.json`（`round-3.check.json` は exit 0）。
  - 経過：round 1 は合格（P2 4）、round 2 は合格（P2 2）。どちらの P2 も実装担当を迷わせる・意味に関わるので直して見直した（`review-response.md`）。
  - 固定（sha256）：requirement.cue `90832014b1d25383a9a0cd6da1498f5a40704d35ae0ddb23c82a6902226d7a0c`、design.cue `35f2cd6ed16cef85c8b6fb410964aa5f93abd82ff7509ee332babcb1ecc33023`、plan.cue `b9eddf076fb2980ac74337ce5b6c1aa70ba4ac0cfcdb81215a6b12d97760315d`（plan.cue は status の更新を除く）。
  - 統括の判断（2026-12-04）：Rope の `MoveGlobal` が書き換えない import は、影の上の自前の前処理で書き換える（提案 A）。epic-00003 の design.cue D-03 に追記済み。

## 実装記録

- S-01 着手、仕様判断待ち。製品側の HEAD は開始コミット `47eb7966462951a12e0819253515c22345285db4`。基準検証の記録は `.workbench/implement/iss-00010/start.md`。
  - `uv run python -IB .workbench/implement/iss-00010/rope-repro.py` で、Rope 1.16.0 と本リポジトリの `open_project` を使い、一時ディレクトリ内に `src/pkg/__init__.py`、`src/pkg/a.py`、`src/pkg/b.py` を作って再現した。`preferred_import_style = "from-global"` とし、`a.py` の `value` を `MoveGlobal.get_changes` で `b.py` へ移した。
  - `a.py` が `value = 1`、`b.py` が `from pkg.a import value` または `from pkg.a import value as value` の場合、計算後は `a.py` が空になり、`b.py` では旧 import が定義の前に残る。子プロセスの `import pkg.b` は `ImportError` で終了した。クラスの対照では、同名の別名あり・なしの両方で旧 import が消え、import に成功した。変数では D-04 の Rope の計算と D-05 の相対 import の絶対化だけでは R-02、T-03 を満たせない。
  - `a.py` が `value = 1; keep = 2`、`b.py` が空の場合、`a.py` が空になり、`b.py` に両方の代入が入った。D-03 の手順6は `value` を認め、D-06 は選択されていない `keep` の移動を検出しない。対象を1つの名前に限る契約を守るには、同じ行の別文を分離して移すか、明示的に拒否する規則が必要。
  - 推奨は、移動先の該当 import の別名だけを AST で特定して影の前処理で除き、同じ行の別文と一緒に移動されうる定義は事前に診断して止めること。対応範囲とテストを正本で決め直してから再開する。
  - 開始コミットの基準検証では、`uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`git diff --check 47eb796` が終了コード0。`uv run pytest` は611件成功、2件失敗、59件スキップ。失敗は `test_backend_pipe_and_child_lifetime` の detached=True の2ケース、スキップは TypeScript テスト依存の未配置。サンドボックス外で同テストを単独実行すると、その2ケースは成功し、別の detached=False のケースが `BACKEND_TIMEOUT` で失敗した。
