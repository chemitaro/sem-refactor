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

- Python バックエンドの move-symbol：トップレベルのクラス・関数・変数の、既存・新しいモジュールへの移動、名前で import する文の影の上の前処理、移動の後の事後の検査、IMPORT_REMOVED の警告、leftover_patterns。実装は Codex gpt-6.2-sol / medium（d030d77、0d644d0、ffff6eb、c73fadb）。PR #23。

## Verification

- 最終品質ゲート iss-00010-fqg1 は c73fadb で合格（詳細は `## レビュー記録`）。PR #23（https://github.com/chemitaro/sem-refactor/pull/23）の CI：run 47313777064（head c73fadb）が success。GitHub は MERGEABLE・CLEAN（2026-12-04T10:17Z 観測、watch-pr-checks exit 0、OBSERVED_CI_PASS）。

## Residual Risks / Follow-ups

- 前処理が書き換えた UTF-8 BOM 付きのファイルから BOM が落ちる（FQG P3、意味は変わらない）。
- 宣言名の綴りが NFKC 正規形と異なるシンボルは Rope 1.16 の制約で ENGINE_ERROR（F-05 の解釈。タスク担当、2026-12-04）。
- クラスのメンバー、条件の中の定義、`__init__.py`・`.pyi`、新しいディレクトリへの移動、利用側の名前の衝突の確かめは Phase 2。

## レビュー記録

- 仕様のレビュー（spec-reviewer、Opus 5.5 / medium、standard）：round 3 で合格（2026-12-04）。P0〜P3 0。結果は worktree の `.workbench/spec-review/iss-00010/round-3.json`（`round-3.check.json` は exit 0）。
  - 経過：round 1 は合格（P2 4）、round 2 は合格（P2 2）。どちらの P2 も実装担当を迷わせる・意味に関わるので直して見直した（`review-response.md`）。
  - 固定（sha256）：requirement.cue `90832014b1d25383a9a0cd6da1498f5a40704d35ae0ddb23c82a6902226d7a0c`、design.cue `35f2cd6ed16cef85c8b6fb410964aa5f93abd82ff7509ee332babcb1ecc33023`、plan.cue `b9eddf076fb2980ac74337ce5b6c1aa70ba4ac0cfcdb81215a6b12d97760315d`（plan.cue は status の更新を除く）。
  - 統括の判断（2026-12-04）：Rope の `MoveGlobal` が書き換えない import は、影の上の自前の前処理で書き換える（提案 A）。epic-00003 の design.cue D-03 に追記済み。

- 仕様の変更と再レビュー（2026-12-04）：実装担当が S-01 の前に、Rope 1.16.0 で (1) 移動先の移動元からの変数の名前の import が消えず ImportError になること、(2) `value = 1; keep = 2` で keep も動くことを再現した（`.workbench/implement/iss-00010/rope-repro.py`、タスク担当も実行して確認）。実装担当の推奨の案をタスク担当が採り、移動先の該当の別名を前処理で除くこと（design D-05）と、定義の行にほかの文があれば止めること（`shared_line`、D-03）を足した。round 4 で合格（P0〜P3 0。`.workbench/spec-review/iss-00010/round-4.json`、`round-4.check.json` は exit 0。経過は `review-response.md`）。
  - 新しい固定（sha256）：requirement.cue `7160720a20031412ad54ead1544648e668bfabbf7c6ebded9a9f74c8a0cd5cbe`、design.cue `9ab5a6151639bdc97c93a51521d3c0159f825d2f639c7cd9956e0198347b6241`、plan.cue `ad8d01dae8a4d7784be798fde5d6a5739b270f2a7b41915aa81b77a7af9f32d3`（S-01 が doing の状態。status の更新を除く）。セッションの値と手順の割り当ては変わらない。最初の実装担当（ctx_27988d2b1bc1）は回答の前に終了したので、同じ値で起動し直す。

- 最終品質ゲート（キャンペーン `iss-00010-fqg1`、standard、second_opinion none）：attempt 1 で合格（2026-12-04）。合格したコミット c73fadbde4f9eef0490ef99a2a2afd733dd1e762。
  - 主レビュー（quality-gate-reviewer、Opus 5.5 / medium）：pass、P0〜P2 0、P3 1（FQG-001：前処理が書き換えた UTF-8 BOM 付きのファイルから BOM が落ちる。意味は変わらずプレビューで見える。情報のみ）、coverage complete（`attempts/01/review.check.json` exit 0）。
  - テストの列：6コマンドがすべて終了コード0（pytest 741 件成功、59 件スキップは手元に pnpm の依存がない TypeScript のテスト。`attempts/01/tests/manifest.check.json` exit 0）。
  - closure は worktree の `.workbench/final-quality-gate/iss-00010-fqg1/closure.md`。

## 実装記録

- S-01 着手、仕様判断待ち。製品側の HEAD は開始コミット `47eb7966462951a12e0819253515c22345285db4`。基準検証の記録は `.workbench/implement/iss-00010/start.md`。
  - `uv run python -IB .workbench/implement/iss-00010/rope-repro.py` で、Rope 1.16.0 と本リポジトリの `open_project` を使い、一時ディレクトリ内に `src/pkg/__init__.py`、`src/pkg/a.py`、`src/pkg/b.py` を作って再現した。`preferred_import_style = "from-global"` とし、`a.py` の `value` を `MoveGlobal.get_changes` で `b.py` へ移した。
  - `a.py` が `value = 1`、`b.py` が `from pkg.a import value` または `from pkg.a import value as value` の場合、計算後は `a.py` が空になり、`b.py` では旧 import が定義の前に残る。子プロセスの `import pkg.b` は `ImportError` で終了した。クラスの対照では、同名の別名あり・なしの両方で旧 import が消え、import に成功した。変数では D-04 の Rope の計算と D-05 の相対 import の絶対化だけでは R-02、T-03 を満たせない。
  - `a.py` が `value = 1; keep = 2`、`b.py` が空の場合、`a.py` が空になり、`b.py` に両方の代入が入った。D-03 の手順6は `value` を認め、D-06 は選択されていない `keep` の移動を検出しない。対象を1つの名前に限る契約を守るには、同じ行の別文を分離して移すか、明示的に拒否する規則が必要。
  - 推奨は、移動先の該当 import の別名だけを AST で特定して影の前処理で除き、同じ行の別文と一緒に移動されうる定義は事前に診断して止めること。対応範囲とテストを正本で決め直してから再開する。
  - 開始コミットの基準検証では、`uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`git diff --check 47eb796` が終了コード0。`uv run pytest` は611件成功、2件失敗、59件スキップ。失敗は `test_backend_pipe_and_child_lifetime` の detached=True の2ケース、スキップは TypeScript テスト依存の未配置。サンドボックス外で同テストを単独実行すると、その2ケースは成功し、別の detached=False のケースが `BACKEND_TIMEOUT` で失敗した。

- S-01 `d030d7713c255599738d20e8ad6945c5fd1d2b9d`。要求の受け付け、パスとシンボルの規則、Rope の定義移動、既存・新規モジュールの ChangePlan、旧修飾名を実装。T-01〜T-05 を検証した。元のソースは既存のディレクトリ記述子経由の読み取りを使い、列挙の判定はパスの綴りを含め影のファイル一覧と突き合わせる。Rope の import 設定は計算の間だけ変更する。
  - 最初に新規モジュールへの移動の子プロセステストで `operation_not_implemented` を確認し、実装後に同テストが成功。追加で要求・パス・束縛・構文・エンジン例外・版・競合と、既存・新規へのクラス・関数・変数の移動を検証した。
  - `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 47eb796` はすべて終了コード0。pytest は689件成功、既存の TypeScript 依存未配置により59件スキップ、既存の Rope 非推奨警告2件。開始時に失敗した子プロセス寿命のテストは今回成功した。
  - S-01 は `doing`。Rope 1.16.0 の追加制約について判断待ち。`uv run python -IB .workbench/implement/iss-00010/rope-nfkc-repro.py` で、移動元が `ｖａｌｕｅ = 1`、`def ｖａｌｕｅ(): ...`、`class Ｖａｌｕｅ: ...` のとき、AST で束縛を正規形の名前として解決できても Rope がそれぞれ `RefactoringError` または `MismatchedTokenError` を返すことを再現した。応答は `ENGINE_ERROR` でプランはない。正規形のソースに等価な要求名、および正規形の非 ASCII 名 `café` は成功した。F-05 のエンジン制約として適用範囲を明記する案を推奨する。

- S-01 完了 `0d644d0eb8d34a46aae2ce22125b2f83153a9fc4`（実装コミット `d030d7713c255599738d20e8ad6945c5fd1d2b9d`）。逸脱と判断。タスク担当は、ソース上の宣言名の綴りが NFKC 正規形と異なる場合の Rope の失敗を既存の F-05 の解釈として扱うと判断した。仕様の意味と固定のハッシュは維持する。再現は `.workbench/implement/iss-00010/rope-nfkc-repro.py`。Rope 1.16.0 の変数の `RefactoringError`、関数とクラスの `MismatchedTokenError` を、いずれも `ENGINE_ERROR`、部分プランなし、対象変更なし、影なしの回帰テストで固定した。
  - `uv run pytest -q tests/test_python_move_symbol.py -k non_nfkc` は Python 3.15.2 で3件成功。Python 3.11.10 と 3.14.10 の隔離環境（`uv run --isolated --locked --no-python-downloads --python <版>`）でも同じ選択が各3件成功。
  - `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 47eb796` が終了コード0。pytest は692件成功、59件スキップ、既存の Rope 非推奨警告2件。開始時に失敗した子プロセス寿命のテストは今回成功した。

- S-02 完了 `ffff6eb232f0d46d00a606a1071b778c40d78371`。T-06〜T-08 を検証した。前処理は AST の UTF-8 バイト列の位置を文字位置に直し、`tokenize` で文中のコメントを検出する。編集は末尾から適用し、既存の移動先の直下では該当の別名だけ除く。書き換えの結果は Rope の変更セットとして影に適用する。
  - 事後の検査では元・Rope の直前・最終の内容を用い、名前の import とモジュール属性の参照を索引化して漏れと外部の利用を確認する。理由・パス・行順で先頭の誤りを選び、ほかの件数も返す。Rope が消した未使用 import の警告はパス・名前順。移動先に定義が0件のときの行は1、複数件のときは2件目の行を使う。
  - 先行テストで相対 import、複数の名前の文の分割、新しい循環 import、残った参照の優先順と件数を順に確認した。Python 3.11.10・3.14.10 の隔離環境でも S-02 の対象を各42件確認した。
  - `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 47eb796` が終了コード0。pytest は734件成功、59件スキップ、既存の Rope 非推奨警告2件。開始時に失敗した子プロセス寿命のテストは今回成功した。

- S-03 完了 `c73fadbde4f9eef0490ef99a2a2afd733dd1e762`。T-09 の5ケース（`class_existing`、`class_new`、`function_new`、`variable_existing`、`variable_new`）と T-10 の回帰を検証した。プレビュー前後で対象のバイト列とパスが一致し、適用後の木が5つの期待の木と一致する。Git の状態は意図した編集・作成と無視される `.venv/` のみ。文字列参照の `LEFTOVER_REFERENCE`、`IMPORT_REMOVED`、既存・新規モジュールの利用側と再エクスポートを確認した。
  - fixture で観察した Rope の空行や import 順を期待の木に固定した。適用後の子プロセスは `-I -B` で起動し、隔離モードが `PYTHONPATH` を自動で取り込まないため、テストが指定した2パスを子プロセス内で明示的に `sys.path` に加える。README の開発節に対応範囲と NFKC 綴りのエンジン制約を記載した。
  - `uv run pytest -q tests/test_python_integration.py` は10件成功。最後の通し5ケースは `-k move_symbol` で Python 3.15.2、3.11.10、3.14.10 の各環境で成功。移動先の親の途中が通常ファイルの場合と、新規移動先で循環が生じる事後検査も補った。
  - `uv sync --locked`、`uv run ruff check`、`uv run ruff format --check`、`uv run pyright`、`uv run pytest`、`git diff --check 47eb796` が終了コード0。pytest は741件成功、TypeScript テスト依存の未配置で59件スキップ、既存の Rope 非推奨警告2件。開始時に失敗した子プロセス寿命のテストは今回成功した。
